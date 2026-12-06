# frozen_string_literal: true

# Replacement for the venerable infomon.lic script used in Lich4 and Lich5 (03/01/23)
# Supports Ruby 3.X builds
#
#     maintainer: elanthia-online
#   contributors: Tillmen, Shaelun, Athias
#           game: Gemstone
#           tags: core
#       required: Lich > 5.6.2
#        version: 2.0
#         Source: https://github.com/elanthia-online/scripts

require 'sequel'
require 'tmpdir'
require 'logger'
require 'timeout'
require_relative '../common/sqlite_connection'
require_relative 'infomon/cache'
require_relative '../common/watchable'

# Namespace for the Lich scripting engine.
module Lich
  # Namespace for GemStone IV-specific functionality.
  module Gemstone
    # In-game information monitor: a persistent key-value store for character data.
    #
    # Infomon provides thread-safe, durable storage backed by an SQLite database shared
    # by all characters in a Lich instance. Data is cached in memory for fast access and
    # written asynchronously to minimize game-window lag. When the database is locked by
    # another Lich process, writes are held back and retried with exponential backoff.
    #
    # All keys are normalized to lowercase with spaces and hyphens converted to underscores.
    # Values must be Integer, String, true, false, or nil.
    #
    # @example Store and retrieve a boolean setting
    #   Infomon.set('autoloot', true)
    #   Infomon.get_bool('autoloot') #=> true
    #
    # @example Batch upsert for performance
    #   Infomon.upsert_batch({"spell_rank_1" => 10, "spell_rank_2" => 15})
    module Infomon
      extend Lich::Common::Watchable
      $infomon_debug = ENV["DEBUG"]
      # use temp dir in ci context
      @root = defined?(DATA_DIR) ? DATA_DIR : Dir.tmpdir
      @file = File.join(@root, "infomon.db")
      # Same Ruby busy handler as lich.db3, so a lock held by another Lich process
      # (infomon.db is shared by every character's process) doesn't freeze this one.
      @db   = Lich.open_sequel_sqlite(@file)
      @cache ||= Infomon::Cache.new
      @cache_loaded = false
      @db.loggers << Logger.new($stdout) if ENV["DEBUG"]
      @sql_queue ||= Queue.new
      @sql_mutex ||= Mutex.new
      # keys whose last attempted write failed; cleared by a later successful write.
      # Plain Hash like Cache: mutated by the worker thread and reset!; single ops are GVL-atomic.
      @unpersisted ||= {}
      # true once a write failure has been shown in game; any successful write clears it
      @failure_reported = false
      # Writes held back while the database is busy (locked by another Lich process).
      # Replayed in order once the lock frees, so a stuck lock costs one lock wait
      # per backoff window instead of one per queued write. Guarded by @deferred_lock.
      BUSY_BACKOFF_START_S = 2.0 unless const_defined?(:BUSY_BACKOFF_START_S)
      # Maximum backoff interval (seconds) when the database is locked by another Lich process.
      # Backoff doubles from BUSY_BACKOFF_START_S up to this ceiling.
      #
      # @return [Float]
      BUSY_BACKOFF_MAX_S = 30.0 unless const_defined?(:BUSY_BACKOFF_MAX_S)
      # Maximum number of writes queued while the database is busy.
      # Older writes are dropped and marked unpersisted for retry if this limit is exceeded.
      #
      # @return [Integer]
      MAX_DEFERRED_WRITES = 5000 unless const_defined?(:MAX_DEFERRED_WRITES)
      @deferred ||= []
      @deferred_lock ||= Mutex.new
      @busy_until = nil # CLOCK_MONOTONIC time before which no write is attempted
      @busy_backoff = nil # next backoff in seconds; nil = BUSY_BACKOFF_START_S (no busy streak)

      # Returns the in-memory cache of key-value pairs.
      #
      # @return [Infomon::Cache]
      def self.cache
        @cache
      end

      # Returns the filesystem path to the SQLite database file.
      #
      # @return [String]
      def self.file
        @file
      end

      # Returns the Sequel database connection.
      #
      # @return [Sequel::Database]
      def self.db
        @db
      end

      # Returns the mutex protecting database access.
      #
      # @return [Mutex]
      # @api private
      def self.mutex
        @sql_mutex
      end

      # Acquires the database mutex if not already owned by this thread.
      # Logs any errors to the game window and Lich log.
      #
      # @return [void]
      # @api private
      def self.mutex_lock
        begin
          self.mutex.lock unless self.mutex.owned?
        rescue StandardError
          respond "--- Lich: error: Infomon.mutex_lock: #{$!}"
          Lich.log "error: Infomon.mutex_lock: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
        end
      end

      # Releases the database mutex if owned by this thread.
      # Logs any errors to the game window and Lich log.
      #
      # @return [void]
      # @api private
      def self.mutex_unlock
        begin
          self.mutex.unlock if self.mutex.owned?
        rescue StandardError
          respond "--- Lich: error: Infomon.mutex_unlock: #{$!}"
          Lich.log "error: Infomon.mutex_unlock: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
        end
      end

      # Runs the block holding the Infomon mutex. Re-entrant: a caller that already
      # owns it (the parser holds it across a section) keeps it afterwards.
      def self.with_mutex(&block)
        return yield if self.mutex.owned?

        self.mutex.synchronize(&block)
      end

      # Returns the queue of pending SQL operations.
      #
      # @return [Queue]
      # @api private
      def self.queue
        @sql_queue
      end

      # Returns the current time as a UTC Unix timestamp (seconds since epoch as a float).
      #
      # @return [Float]
      def self.current_timestamp
        Time.now.utc.to_f
      end

      # Validates that the character name has been loaded from the game server.
      # Raises an error and prints the backtrace if XMLData.name is not yet available.
      #
      # @return [void]
      # @raise [RuntimeError] if XMLData.name is empty or nil
      # @api private
      def self.context!
        return unless XMLData.name.empty? or XMLData.name.nil?
        puts Exception.new.backtrace
        fail "cannot access Infomon before XMLData.name is loaded"
      end

      # Returns the database table name for the current character.
      # Format: "<game>_<charactername>" (e.g., "gemstone_mycharacter").
      # Requires XMLData.name and XMLData.game to be loaded.
      #
      # @return [Symbol]
      # @raise [RuntimeError] if character name is not yet loaded
      def self.table_name
        self.context!
        ("%s_%s" % [XMLData.game, XMLData.name]).to_sym
      end

      # Drops the character's data table, clears the cache and pending writes, and rebuilds the schema.
      # Used when the table structure is stale or when explicitly resetting all data.
      # Acquires the database mutex for the entire operation.
      #
      # @return [Sequel::Dataset] the new table reference
      # @api private
      def self.reset!
        self.with_mutex do
          Infomon.db.drop_table?(self.table_name)
          self.cache.clear
          @unpersisted.clear
          # pending writes were for the table just dropped
          @deferred_lock.synchronize { @deferred.clear }
          # the drop above just wrote to the file, so any busy streak is over
          @busy_until = nil
          @busy_backoff = nil
          @failure_reported = false
          @cache_loaded = false
          Infomon.setup!
        end
      end

      # Returns the character's database table, creating it if needed.
      # Lazily calls setup! on first access.
      #
      # @return [Sequel::Dataset]
      def self.table
        @_table ||= self.setup!
      end

      # Initializes the database table for the character.
      # Creates the table with columns (key, value, updated_at) if it does not exist.
      # If the table exists but lacks the updated_at column, drops and recreates it.
      # Acquires the database mutex.
      #
      # @return [Sequel::Dataset] the character's table
      # @api private
      def self.setup!
        stale = false
        # with_mutex releases the lock if a DB call raises (e.g. the database is busy)
        self.with_mutex do
          # Check if table exists but missing updated_at column
          if @db.table_exists?(self.table_name)
            columns = @db.schema(self.table_name).map { |col| col[0] }
            stale = !columns.include?(:updated_at)
          end

          unless stale
            @db.create_table?(self.table_name) do
              text :key, primary_key: true
              any :value
              float :updated_at
            end
          end
        end
        return self.reset! if stale

        @_table = @db[self.table_name]
      end

      # Populates the in-memory cache from the database, excluding keys with pending writes.
      # Called automatically before the first get() on a key; subsequent calls are a no-op.
      # Pending writes take precedence over disk values (a pending delete returns nil).
      #
      # @return [void]
      # @api private
      def self.cache_load
        sleep(0.01) if XMLData.name.empty?
        dataset = Infomon.table
        h = dataset.map(:key).zip(dataset.map(:value)).to_h
        # Disk only fills keys this session hasn't touched. A cached value was set this
        # session, so it is newer than the row, even if its write is still queued or held
        # back while the database is busy; a key with a deferred write and no cached
        # value is a pending delete!.
        pending = @deferred_lock.synchronize { @deferred.flat_map { |_sql, keys| keys } }.to_h { |key| [key, true] }
        h.each { |key, value| self.cache.put(key, value) unless self.cache.include?(key) || pending.key?(key) }
        @cache_loaded = true
      end

      # Normalizes a key: converts to lowercase, replaces spaces and hyphens with underscores,
      # and collapses runs of underscores to a single underscore.
      #
      # @param key [String, Symbol] the input key
      # @return [String] the normalized key
      # @example
      #   Infomon._key('My Key-Name') #=> "my_key_name"
      # @api private
      def self._key(key)
        key.to_s.downcase.tr(' -', '_').gsub(/_+/, '_')
      end

      # Coerces a value to its canonical type: converts string "true" to true,
      # string "false" to false, and returns other values unchanged.
      #
      # @param val [String, Boolean, Integer, nil] the input value
      # @return [String, Boolean, Integer, nil] the coerced value
      # @api private
      def self._value(val)
        return true if val.to_s == "true"
        return false if val.to_s == "false"
        return val
      end

      AllowedTypes = [Integer, String, NilClass, FalseClass, TrueClass]
      # Validates that a value is an allowed type (Integer, String, nil, true, or false).
      # Raises an error with details if validation fails.
      #
      # @param key [String, Symbol] the key (used only in error messages)
      # @param value [Integer, String, Boolean, nil] the value to validate
      # @return [Integer, String, Boolean, nil] the coerced value via _value()
      # @raise [RuntimeError] if value is not an allowed type
      # @api private
      def self._validate!(key, value)
        return self._value(value) if AllowedTypes.include?(value.class)
        raise "infomon:insert(%s) was called with %s\nmust be %s\nvalue=%s" % [key, value.class, AllowedTypes.map(&:name).join("|"), value]
      end

      # Retrieves the value for a key, returning nil if not found.
      # Loads the cache on first access, then returns cached values for performance.
      # If a write for this key is deferred (database busy), returns nil (treats it as a pending delete).
      # Flushes the write queue before reading from disk to ensure consistency.
      #
      # @param key [String, Symbol] the key to retrieve
      # @return [Integer, String, Boolean, nil] the value, or nil if not found
      # @example
      #   Infomon.set('favor', 100)
      #   Infomon.get('favor') #=> 100
      def self.get(key)
        self.cache_load if !@cache_loaded
        key = self._key(key)
        val = self.cache.get(key) {
          # Flush queue before reading from DB to ensure we see latest writes
          self.flush
          # A write for this key is still deferred (database busy). A pending set keeps the
          # key cached, so this is a pending delete!: the row on disk is about to go, and
          # caching it would outlive the DELETE.
          next nil if self.pending_write?(key)

          begin
            self.mutex.synchronize do
              begin
                db_result = self.table[key: key]
                if db_result
                  db_result[:value]
                else
                  nil
                end
              rescue => exception
                pp(exception)
                nil
              end
            end
          rescue StandardError
            respond "--- Lich: error: Infomon.get(#{key}): #{$!}"
            Lich.log "error: Infomon.get(#{key}): #{$!}\n\t#{$!.backtrace.join("\n\t")}"
          end
        }
        return self._value(val)
      end

      # Retrieves a boolean value for a key, with lenient type coercion.
      # Returns true if the value is true or 1, false otherwise.
      # Always returns a boolean (never nil).
      #
      # @param key [String, Symbol] the key to retrieve
      # @return [Boolean] true if the value is true or 1; false otherwise
      # @example
      #   Infomon.set('autoloot', true)
      #   Infomon.get_bool('autoloot') #=> true
      #   Infomon.get_bool('nonexistent') #=> false
      def self.get_bool(key)
        value = Infomon.get(key)
        if value.is_a?(TrueClass) || value.is_a?(FalseClass)
          return value
        elsif value == 1
          return true
        else
          return false
        end
      end

      # Retrieves the last-updated timestamp for a key (Unix time as float), or nil if not found.
      # Does not trigger a cache load; reads directly from the database.
      #
      # @param key [String, Symbol] the key to look up
      # @return [Float, nil] the Unix timestamp when the key was last written, or nil if not found
      def self.get_updated_at(key)
        key = self._key(key)
        begin
          self.mutex.synchronize do
            db_result = self.table[key: key]
            if db_result
              db_result[:updated_at]
            else
              nil
            end
          end
        rescue StandardError
          respond "--- Lich: error: Infomon.get_updated_at(#{key}): #{$!}"
          Lich.log "error: Infomon.get_updated_at(#{key}): #{$!}\n\t#{$!.backtrace.join("\n\t")}"
          nil
        end
      end

      # Inserts or replaces a row in the database table using a SQL REPLACE conflict strategy.
      # This is a low-level method; consider set() or upsert_batch() for typical use.
      #
      # @param args [Array] arguments passed to Sequel's insert method
      # @return [Integer] the number of rows affected
      # @api private
      def self.upsert(*args)
        self.table
            .insert_conflict(:replace)
            .insert(*args)
      end

      # Sets a key-value pair in the cache and queues a write to the database.
      # If the key is already cached with the same value and has no pending write failure,
      # returns :noop without queuing a write.
      #
      # @param key [String, Symbol] the key to set
      # @param value [Integer, String, Boolean, nil] the value to store
      # @return [Symbol, nil] returns :noop if no write was necessary; otherwise nil
      # @raise [RuntimeError] if value is not an allowed type
      # @example
      #   Infomon.set('autoloot', true)
      #   Infomon.set('autoloot', true) #=> :noop (already set)
      def self.set(key, value)
        key = self._key(key)
        value = self._validate!(key, value)
        return :noop if !@unpersisted.key?(key) && self.cache.include?(key) && self.cache.get(key) == value
        self.cache.put(key, value)
        # queue items are [sql, keys] so a failed write can mark its keys unpersisted
        self.queue << ["INSERT OR REPLACE INTO %s (`key`, `value`, `updated_at`) VALUES (%s, %s, %s)
      on conflict(`key`) do update set value = excluded.value, updated_at = excluded.updated_at;" % [self.db.literal(self.table_name), self.db.literal(key), self.db.literal(value), current_timestamp], [key]]
      end

      # Removes a key from the cache and queues a DELETE from the database.
      #
      # @param key [String, Symbol] the key to delete
      # @return [void]
      # @example
      #   Infomon.delete!('old_setting')
      def self.delete!(key)
        key = self._key(key)
        self.cache.delete(key)
        self.queue << ["DELETE FROM %s WHERE key = (%s);" % [self.db.literal(self.table_name), self.db.literal(key)], [key]]
      end

      # Flush all pending SQL operations and wait for completion.
      # This is a barrier: when it returns, every write queued before it has run,
      # except while the database is busy, when some may still be held back for
      # retry and have not landed yet (see drain_writes).
      # Returns true once the barrier is reached, false on timeout.
      def self.flush(timeout_seconds: 5)
        return true if self.queue.empty?

        # Create a barrier token - a Queue that the worker will signal when reached
        barrier = ::Queue.new
        self.queue << barrier

        # Wait for the worker to signal completion (with timeout)
        begin
          ::Timeout.timeout(timeout_seconds) { barrier.pop }
          true
        rescue ::Timeout::Error
          Lich.log "warning: Infomon.flush timed out after #{timeout_seconds}s"
          false
        end
      end

      # Inserts or replaces multiple key-value pairs in a single batch write for performance.
      # Accepts a Hash or an array of [key, value] pairs. Only accepts Integer and String values.
      # Returns :noop if all pairs are already cached with identical values.
      # Updates the cache and queues a single INSERT OR REPLACE statement.
      #
      # @param blob [Array] a single-argument Hash like {"key1" => value1, "key2" => value2}
      # @return [Symbol, nil] returns :noop if no write was necessary; otherwise nil
      # @raise [RuntimeError] if any value is not Integer or String
      # @example
      #   Infomon.upsert_batch({"spell_1" => 10, "spell_2" => 15})
      def self.upsert_batch(*blob)
        updated = (blob.first.map { |k, v| [self._key(k), self._validate!(k, v)] } - self.cache.to_a.reject { |k, _| @unpersisted.key?(k) })
        return :noop if updated.empty?
        now = current_timestamp
        pairs = updated.map { |key, value|
          (value.is_a?(Integer) or value.is_a?(String)) or fail "upsert_batch only works with Integer or String types"
          # add the value to the cache
          self.cache.put(key, value)
          %[(%s, %s, %s)] % [self.db.literal(key), self.db.literal(value), now]
        }.join(", ")
        # queue sql statement to run async
        self.queue << ["INSERT OR REPLACE INTO %s (`key`, `value`, `updated_at`) VALUES %s
      on conflict(`key`) do update set value = excluded.value, updated_at = excluded.updated_at;" % [self.db.literal(self.table_name), pairs], updated.map(&:first)]
      end

      # True when the failure is SQLite's "database is locked" (Sequel wraps it).
      def self.busy_error?(error)
        defined?(::SQLite3::BusyException) &&
          (error.is_a?(::SQLite3::BusyException) || error.cause.is_a?(::SQLite3::BusyException))
      end

      # Returns the current time as measured by CLOCK_MONOTONIC (not affected by system clock adjustments).
      # Used internally for backoff timing when the database is busy.
      #
      # @return [Float] seconds since an arbitrary epoch
      # @api private
      def self.monotonic_now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      # True when a write for `key` is held back while the database is busy.
      def self.pending_write?(key)
        @deferred_lock.synchronize do
          @deferred.any? { |_sql, keys| keys.include?(key) }
        end
      end

      # Returns true if writes are currently held back due to database busy backoff.
      # Used by the writer thread to decide whether to retry deferred writes.
      #
      # @return [Boolean] true if the backoff deadline has not yet passed
      # @api private
      def self.write_cooling_down?
        !@busy_until.nil? && self.monotonic_now < @busy_until
      end

      # Next item for the writer thread. While writes are deferred it waits only until
      # the backoff ends, so they are retried even if nothing new is queued. nil = timed out.
      def self.next_queue_item
        wait = @deferred_lock.synchronize do
          next nil if @deferred.empty?

          @busy_until ? [@busy_until - self.monotonic_now, 0].max : 0
        end
        wait.nil? ? self.queue.pop : self.queue.pop(timeout: wait)
      end

      # Adds a write to the pending list; past the cap the oldest are dropped and marked
      # unpersisted, like any other failed write.
      def self.defer_write(item)
        dropped = 0
        @deferred_lock.synchronize do
          @deferred << item
          while @deferred.size > MAX_DEFERRED_WRITES
            @deferred.shift[1].each { |key| @unpersisted[key] = true }
            dropped += 1
          end
        end
        Lich.log "warning: Infomon dropped #{dropped} pending write(s) while the database stayed busy" if dropped > 0
      end

      # Runs pending writes in order until one finds the database busy.
      def self.drain_writes
        loop do
          return if self.write_cooling_down?

          item = @deferred_lock.synchronize { @deferred.first }
          return unless item

          outcome = self.attempt_write(item)
          return if outcome == :busy

          @deferred_lock.synchronize { @deferred.shift if @deferred.first.equal?(item) }
        end
      end

      # One attempt at one pending write (the head of @deferred). Returns :ok, :busy (keep
      # it pending, back off), :failed (drop it; its keys are marked unpersisted so a later
      # set retries) or :stale (reset! cleared it while this thread waited for the mutex).
      def self.attempt_write(item)
        sql, keys = item
        write_error = nil
        report_in_game = false
        busy = false
        stale = false
        Infomon.mutex.synchronize do
          # reset! clears @deferred and rebuilds the table under this mutex. If it ran
          # while this thread waited here, the write was for the dropped table and must
          # not land in the new one.
          stale = !@deferred_lock.synchronize { @deferred.first.equal?(item) }
          next if stale

          begin
            Infomon.db.run(sql)
            # Safe to clear: the queue is FIFO, so any later write for these keys
            # runs after this and re-marks them if it fails.
            keys.each { |key| @unpersisted.delete(key) }
            @failure_reported = false
            @busy_until = nil
            @busy_backoff = nil
          rescue StandardError => e
            # Keep the cached value (Infomon's view of the game) and mark the keys so
            # the next set/upsert_batch of the same value is retried instead of a :noop.
            report_in_game = !@failure_reported
            @failure_reported = true
            keys.each { |key| @unpersisted[key] = true }
            write_error = e
            if self.busy_error?(e)
              busy = true
              backoff = @busy_backoff || BUSY_BACKOFF_START_S
              @busy_until = self.monotonic_now + backoff
              @busy_backoff = [backoff * 2, BUSY_BACKOFF_MAX_S].min
            end
          end
        end
        return :stale if stale
        return :ok unless write_error

        # Reported after releasing the DB mutex so a slow client write can't hold it.
        # The game window gets one short line per failure streak (a streak ends at
        # the next successful write); the log gets every failure in full.
        if report_in_game
          if busy
            respond "--- Lich: warning: Infomon database is busy (locked by another Lich session); writes are delayed and will be retried"
          else
            shown = keys.first(3).join(', ')
            shown += ', ...' if keys.size > 3
            respond "--- Lich: error: Infomon write failed for #{keys.size} key(s) (#{shown}): #{write_error.message}"
          end
        end
        Lich.log "error: Infomon write #{busy ? 'deferred (database busy)' : 'failed'} for #{keys.join(', ')}: #{write_error.class}: #{write_error.message}\n\t#{write_error.backtrace.join("\n\t")}"
        busy ? :busy : :failed
      end

      Thread.new do
        loop do
          item = Infomon.next_queue_item
          begin
            # Handle flush barrier tokens - signal completion and continue
            if item.is_a?(Queue)
              item << :flushed
              next
            end

            # Normal SQL statement processing; a nil item is the backoff timing out
            Infomon.defer_write(item) if item
            Infomon.drain_writes
          rescue StandardError
            respond "--- Lich: error: Infomon ThreadQueue: #{$!}"
            Lich.log "error: Infomon ThreadQueue: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
          end
        end
      end

      # Self-watching thread that triggers initialization when ready
      # Follows the ActiveSpell.watch! pattern for lifecycle management
      def self.watch!
        @init_thread ||= Thread.new do
          begin
            # Wait for character to be ready and dialogs to load
            sleep 0.1 until GameBase::Game.autostarted? && XMLData.name && !XMLData.name.empty? &&
                            !XMLData.dialogs.empty?

            # Run initial setup if needed (GS-specific only, skip for DR)
            if XMLData.game !~ /^DR/ && db_refresh_needed?
              ExecScript.start("Infomon.redo!", { quiet: true, name: "infomon_reset" })
            end

            PostLoad.game_loaded! if defined?(PostLoad)
          rescue StandardError => e
            respond 'Error in Infomon initialization thread'
            respond e.inspect
          end
        end
      end

      require_relative 'infomon/parser'
      require_relative 'infomon/xmlparser'
      require_relative 'infomon/cli'
    end
  end
end

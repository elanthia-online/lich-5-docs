# Carve out from lich.rbw
# class LimitedArray 2024-06-13

# Namespace for the Lich scripting engine.
module Lich
  # Namespace for common Lich utilities and data structures.
  module Common
    # Bounded script buffer with condition-variable-backed blocking reads.
    class LimitedArray < Array
      # Array of mutator method names that require synchronization.
      #
      # These methods modify the array and are wrapped with mutex protection
      # to ensure thread-safe concurrent access.
      #
      # @return [Array<Symbol>] frozen list of synchronized mutator method names
      SYNCHRONIZED_ARRAY_MUTATORS = %i[
        collect! compact! delete delete_at delete_if filter! keep_if map! pop
        reject! reverse! rotate! select! shuffle! slice! sort! sort_by! uniq!
      ].freeze
      # Subset of mutator methods that return an Enumerator when called without a block.
      #
      # When these methods are invoked without a block, they return an Enumerator
      # for lazy evaluation instead of immediately modifying the array.
      #
      # @return [Array<Symbol>] frozen list of enumerator mutator method names
      ENUMERATOR_MUTATORS = %i[collect! delete_if filter! keep_if map! reject! select! sort_by!].freeze

      # Unbound method reference for Array#push without synchronization.
      #
      # Used internally to invoke the base Array push behavior while maintaining
      # control over synchronization and buffer overflow trimming.
      #
      # @return [Method] unbound instance method for push
      RAW_PUSH    = Array.instance_method(:push)
      # Unbound method reference for Array#unshift without synchronization.
      #
      # Used internally to invoke the base Array unshift behavior while maintaining
      # control over synchronization and buffer overflow trimming.
      #
      # @return [Method] unbound instance method for unshift
      RAW_UNSHIFT = Array.instance_method(:unshift)
      # Unbound method reference for Array#shift without synchronization.
      #
      # Used internally to invoke the base Array shift behavior while maintaining
      # control over synchronization and buffer trimming.
      #
      # @return [Method] unbound instance method for shift
      RAW_SHIFT   = Array.instance_method(:shift)
      # Unbound method reference for Array#pop without synchronization.
      #
      # Used internally to invoke the base Array pop behavior while maintaining
      # control over synchronization and buffer overflow trimming.
      #
      # @return [Method] unbound instance method for pop
      RAW_POP     = Array.instance_method(:pop)
      # Unbound method reference for Array#empty? without synchronization.
      #
      # Used internally to check if the array is empty within synchronized blocks.
      #
      # @return [Method] unbound instance method for empty?
      RAW_EMPTY   = Array.instance_method(:empty?)
      # Unbound method reference for Array#length without synchronization.
      #
      # Used internally to check array size for capacity enforcement within
      # synchronized blocks.
      #
      # @return [Method] unbound instance method for length
      RAW_LENGTH  = Array.instance_method(:length)
      # Unbound method reference for Array#clear without synchronization.
      #
      # Used internally to invoke the base Array clear behavior within
      # synchronized blocks.
      #
      # @return [Method] unbound instance method for clear
      RAW_CLEAR   = Array.instance_method(:clear)
      # Unbound method reference for Array#dup without synchronization.
      #
      # Used internally to create a snapshot of array contents within
      # synchronized blocks.
      #
      # @return [Method] unbound instance method for dup
      RAW_DUP     = Array.instance_method(:dup)
      # Unbound method reference for Array#index without synchronization.
      #
      # Used internally to find items within synchronized blocks.
      #
      # @return [Method] unbound instance method for index
      RAW_INDEX   = Array.instance_method(:index)

      # Mutex protecting initialization of per-instance synchronization objects.
      #
      # Ensures thread-safe lazy initialization of @mutex and @condition
      # in the #initialize_synchronization method.
      #
      # @api private
      # @return [Mutex] shared initialization lock
      INIT_MUTEX = Mutex.new

      # Initializes a LimitedArray with an optional maximum capacity.
      #
      # Creates a bounded array with a default max_size of 200 elements.
      # When the array exceeds this capacity, oldest elements are removed from
      # the front automatically.
      #
      # @param size [Integer] initial number of elements to reserve (default 0)
      # @param obj [Object] object to fill the initial size with (default nil)
      # @return [void]
      def initialize(size = 0, obj = nil)
        @max_size = 200
        super
        trim_front_locked
      end

      # Returns the maximum capacity of the array.
      #
      # @return [Integer] the maximum number of elements allowed
      def max_size
        synchronize { @max_size }
      end

      # Sets the maximum capacity of the array.
      #
      # If the new capacity is smaller than the current size, elements are
      # removed from the front until the array fits within the limit.
      #
      # @param value [Integer] the new maximum size (must be a positive integer)
      # @return [Integer] the new maximum size
      # @raise [ArgumentError] if value is not a positive Integer
      def max_size=(value)
        unless value.is_a?(Integer) && value.positive?
          raise ArgumentError, 'max_size must be a positive Integer'
        end

        synchronize do
          @max_size = value
          trim_front_locked
        end
      end

      # Appends one or more items to the end of the array and maintains capacity.
      #
      # When items are pushed, any excess elements beyond max_size are removed
      # from the front. All waiting threads are notified of the new data.
      #
      # @param lines [Object] one or more items to append
      # @return [LimitedArray] self
      # @example
      #   buffer.push("line 1", "line 2") #=> #<Lich::Common::LimitedArray: ...>
      def push(*lines)
        synchronize do
          result = RAW_PUSH.bind_call(self, *lines)
          trim_front_locked
          condition.broadcast unless lines.empty?
          result
        end
      end
      alias_method :<<, :push
      alias_method :append, :push

      # Prepends one or more items to the beginning of the array and maintains capacity.
      #
      # When items are unshifted, any excess elements beyond max_size are removed
      # from the end. All waiting threads are notified of the new data.
      #
      # @param lines [Object] one or more items to prepend
      # @return [LimitedArray] self
      # @example
      #   buffer.unshift("first") #=> #<Lich::Common::LimitedArray: ...>
      def unshift(*lines)
        synchronize do
          result = RAW_UNSHIFT.bind_call(self, *lines)
          RAW_POP.bind_call(self) while RAW_LENGTH.bind_call(self) > @max_size
          condition.broadcast unless lines.empty?
          result
        end
      end
      alias_method :prepend, :unshift

      # Concatenates another array to the end, maintaining capacity limits.
      #
      # @param other [Array] array to concatenate
      # @return [LimitedArray] self
      def concat(other)
        bounded_mutation(:concat, other)
      end

      # Replaces the entire contents with the contents of another array,
      # maintaining capacity limits.
      #
      # @param other [Array] array whose contents will replace this array's contents
      # @return [LimitedArray] self
      def replace(other)
        bounded_mutation(:replace, other)
      end

      # Inserts objects at the specified index, maintaining capacity limits.
      #
      # @param index [Integer] the position at which to insert
      # @param objects [Object] one or more objects to insert
      # @return [LimitedArray] self
      def insert(index, *objects)
        bounded_mutation(:insert, index, *objects)
      end

      # Assigns elements by index or range, maintaining capacity limits.
      #
      # Supports assignment by index, range, or index with length:
      # array[0] = value, array[0..2] = values, array[0, 2] = values
      #
      # @param args [Object] index/range and value(s) to assign
      # @return [Object] the assigned value(s)
      def []=(*args)
        bounded_mutation(:[]=, *args)
      end

      # Fills the array with a value or block result, maintaining capacity limits.
      #
      # @param args [Object] value and optional range to fill
      # @return [LimitedArray] self
      def fill(*args, &block)
        bounded_mutation(:fill, *args, &block)
      end

      # Recursively flattens nested arrays in place, maintaining capacity limits.
      #
      # @param args [Integer] optional recursion depth limit
      # @return [LimitedArray, nil] self if elements were flattened, nil if no change
      def flatten!(*args)
        bounded_mutation(:flatten!, *args)
      end

      # Appends an item to the end (alias for #push).
      #
      # @param line [Object] item to append
      # @return [LimitedArray] self
      def shove(line)
        push(line)
      end

      # Returns an empty array; for compatibility with other buffer implementations.
      #
      # @api private
      # @return [Array] always an empty array
      def history
        Array.new
      end

      # Removes and returns the first element(s) from the array.
      #
      # @param args [Integer] optional count of elements to remove
      # @return [Object, Array, nil] the removed element(s), or nil if empty
      def shift(*args)
        synchronize { RAW_SHIFT.bind_call(self, *args) }
      end

      # Checks if the array is empty.
      #
      # @return [Boolean] true if the array contains no elements, false otherwise
      def empty?
        synchronize { RAW_EMPTY.bind_call(self) }
      end

      # Removes all elements from the array.
      #
      # @return [LimitedArray] self
      def clear
        synchronize { RAW_CLEAR.bind_call(self) }
      end

      # Creates a shallow copy of the array's current contents.
      #
      # The returned array is a regular Array, not a LimitedArray, and is
      # not synchronized with the original.
      #
      # @return [Array] snapshot of the array's contents
      def dup
        synchronize { RAW_DUP.bind_call(self) }
      end

      # Wait for and remove the next item, returning nil when timeout expires.
      def wait_shift(timeout = nil)
        mutex.synchronize do
          deadline = monotonic_time + timeout.to_f if timeout
          while RAW_EMPTY.bind_call(self)
            remaining = deadline && deadline - monotonic_time
            return nil if remaining && remaining <= 0

            condition.wait(mutex, remaining)
          end
          RAW_SHIFT.bind_call(self)
        end
      end

      # Attempts to remove and return the first element without blocking.
      #
      # Returns immediately whether or not an element is available.
      #
      # @return [Object, nil] the first element, or nil if the array is empty
      def try_shift
        synchronize do
          return nil if RAW_EMPTY.bind_call(self)

          RAW_SHIFT.bind_call(self)
        end
      end

      # Atomically removes everything up to and including +item+, found by
      # identity (equal?), then puts the last +keep+ removed items before it
      # back at the front.
      #
      # @param item [Object] the boundary to remove through
      # @param keep [Integer] how many items just before the boundary to keep
      # @return [Array, nil] the items up to and including the boundary (with
      #   keep, this still lists the items put back), or nil (nothing removed)
      #   when the boundary is not in the buffer, e.g. because it was evicted
      #   at capacity
      def shift_through(item, keep: 0)
        synchronize do
          index = RAW_INDEX.bind_call(self) { |entry| entry.equal?(item) }
          return nil unless index

          removed = RAW_SHIFT.bind_call(self, index + 1)
          kept = keep.positive? ? removed[0...-1].last(keep) : []
          RAW_UNSHIFT.bind_call(self, *kept) unless kept.empty?
          removed
        end
      end

      # Atomically returns a copy of the entire array and clears it.
      #
      # This method captures the current state and empties the buffer in a single
      # synchronized operation, ensuring no data loss in concurrent scenarios.
      #
      # @return [Array] snapshot of the array's contents before clearing
      def clear_snapshot
        synchronize do
          snapshot = RAW_DUP.bind_call(self)
          RAW_CLEAR.bind_call(self)
          snapshot
        end
      end

      SYNCHRONIZED_ARRAY_MUTATORS.each do |method_name|
        define_method(method_name) do |*args, &block|
          return enum_for(method_name, *args) if block.nil? && ENUMERATOR_MUTATORS.include?(method_name)

          synchronize do
            Array.instance_method(method_name).bind_call(self, *args, &block)
          end
        end
      end

      private

      def initialize_copy(original)
        super
        @mutex = Mutex.new
        @condition = ConditionVariable.new
      end

      def initialize_synchronization
        return if @mutex && @condition

        INIT_MUTEX.synchronize do
          @mutex ||= Mutex.new
          @condition ||= ConditionVariable.new
        end
      end

      def mutex
        initialize_synchronization
        @mutex
      end

      def condition
        initialize_synchronization
        @condition
      end

      def synchronize(&block)
        mutex.synchronize(&block)
      end

      def bounded_mutation(method_name, *args, &block)
        synchronize do
          result = Array.instance_method(method_name).bind_call(self, *args, &block)
          trim_front_locked
          condition.broadcast unless RAW_EMPTY.bind_call(self)
          result
        end
      end

      def trim_front_locked
        RAW_SHIFT.bind_call(self) while RAW_LENGTH.bind_call(self) > @max_size
      end

      def monotonic_time
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end

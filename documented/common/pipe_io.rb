# frozen_string_literal: true

# Namespace for Lich 5, a Ruby scripting engine for text-based games.
module Lich
  # Namespace for common utilities shared across Lich 5.
  module Common
    # Duplex IO adapter that lets stdin/stdout stand in for a front-end client
    # socket in --pipe mode. Reads come from +input+ ($stdin), writes go to
    # +output+ ($stdout).
    #
    # Designed to be wrapped in a SynchronizedSocket, exactly like the real
    # client TCPSocket. The rest of the codebase then talks to $_CLIENT_ the
    # same way it always does (#gets / #write / #puts / #alive? / #close).
    #
    # Liveness is defined as "have not yet hit EOF on the input stream":
    # once #gets returns nil (the upstream pipe closed), #closed? returns true,
    # so SynchronizedSocket#alive? (@alive && !delegate.closed?) flips to false
    # and the normal disconnect/shutdown path runs.
    class PipeIO
      # Upper bound, in seconds, on one readiness wait in #gets. Each wait
      # re-resolves the input's OS handle, so this also bounds how long the
      # reader can watch a handle that a spawn has replaced (see #gets).
      READ_WAIT_SECONDS = 1.0

      # Sets up the duplex IO adapter with input and output streams.
      #
      # @param input [IO] the input stream to read from (default: $stdin)
      # @param output [IO] the output stream to write to (default: $stdout)
      # @return [void]
      def initialize(input: $stdin, output: $stdout)
        @input  = input
        @output = output
        @output.sync = true # pipes must flush downstream output immediately
        @eof = false
      end

      # Client read loop calls this via SynchronizedSocket#method_missing.
      # Returns nil at EOF, which both ends the read loop and marks us closed.
      #
      # Waits for the input to be readable before reading, so an idle reader
      # never has a native read pending. On Windows a synchronous ReadFile
      # pending on stdin blocks CreateProcessW, which Ruby runs with the GVL
      # held, so every Process.spawn / system / Open3 call froze the whole
      # process until the front end sent its next line.
      #
      # The wait is bounded. On Windows IO.select resolves the fd to its OS
      # handle once, on entry, and a spawn that redirects stdin (Open3, or
      # spawn with in:) swaps fd 0's handle while the reader is parked. An
      # unbounded select keeps polling the old handle and never wakes, not
      # even for EOF; each bounded pass picks up the current one.
      #
      # A line already in Ruby's read buffer is returned without waiting
      # (IO.select reports buffered data as readable). A partial line still
      # blocks in the read until its newline arrives.
      #
      # @param args [Array] passed through to the input's #gets
      # @return [String, nil] the next line, or nil at EOF
      def gets(*args)
        nil until IO.select([@input], nil, nil, READ_WAIT_SECONDS)
        line = @input.gets(*args)
        @eof = true if line.nil?
        line
      end

      # Writes data to the output stream.
      #
      # Delegates all arguments to the underlying output stream's write method.
      #
      # @param args [Array] arguments passed to the output stream's write method
      # @return [Integer] number of bytes written
      def write(*args, &block)
        @output.write(*args, &block)
      end

      # Writes lines to the output stream.
      #
      # Delegates all arguments to the underlying output stream's puts method.
      #
      # @param args [Array] arguments passed to the output stream's puts method
      # @return [nil]
      def puts(*args, &block)
        @output.puts(*args, &block)
      end

      # Forwards to the output stream. Process.spawn, system and backticks call
      # $stdout.flush before forking, and $stdout is a SynchronizedSocket around
      # this object in --pipe mode, so without it each spawn raised
      # NoMethodError.
      #
      # @return [PipeIO] self, like IO#flush
      def flush
        @output.flush
        self
      end

      # Consulted (through SynchronizedSocket#alive?) by the server read loop's
      # retry guard and the client thread. True once the input stream is spent.
      def closed?
        @eof
      end

      # Marks the stream as closed and flushes the output.
      #
      # Sets the internal EOF flag to true without closing the underlying file
      # descriptors (preserving $stdin and $stdout for the main process).
      #
      # @return [void]
      def close
        @eof = true
        @output.flush rescue nil
        # Intentionally do not close the $stdin/$stdout file descriptors.
      end

      # Sets the sync mode on the output stream.
      #
      # @param value [Boolean] whether to sync the output stream
      # @return [Boolean] the value passed
      def sync=(value)
        @output.sync = value
      end

      # Returns the sync mode of the output stream.
      #
      # @return [Boolean] whether the output stream is synced
      def sync
        @output.sync
      end
    end
  end
end

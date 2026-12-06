# frozen_string_literal: true

# Namespace for the Lich 5 scripting engine and its public API.
module Lich
  # Namespace for common utilities and facilities shared across Lich 5.
  module Common
    # Namespace for facilities exposed within the execution scope of .lic scripts.
    module ScriptScope
      # Script-local scheduling only; never loads native GLib or replaces Ruby Timeout.
      module GLib
        # Keeps unimplemented calls and constants on the attributed refusal path.
        module Boundary
          # @raise [Gtk::UnsupportedOperation] for unimplemented GLib operations
          def method_missing(name, *, **, &) = Gtk.session.refuse(self, name)

          # Keeps implicit conversions such as Array() and flatten from reaching the refusal.
          # @api private
          def respond_to_missing?(*args)
            super
          end

          # @raise [Gtk::UnsupportedOperation] for unimplemented GLib constants
          def const_missing(name) = Gtk.session.refuse(self, name)
        end
        extend Boundary

        # Owner-bound constructor for scripts that allocate a loop before building UI.
        # The core dispatcher owns execution; nested GLib loops remain unsupported.
        class MainLoop
          # Captures the existing script session without creating a native loop.
          def initialize
            @session = Gtk.session
            @session.style_operation(self, :new) { nil }
          end

          # @raise [Gtk::UnsupportedOperation] nested dispatch is unsupported
          def run
            @session.style_operation(self, :run) { @session.refuse(self, :run) }
          end

          # @raise [Gtk::UnsupportedOperation] no native loop exists to stop
          def quit
            @session.style_operation(self, :quit) { @session.refuse(self, :quit) }
          end
        end

        # Script-local timeout scheduling that runs callbacks after a specified interval.
        #
        # Callbacks may return truthy values to repeat on the next interval; falsy or no
        # return value stops the timer.
        #
        # @example Schedule a callback to run after 2000 milliseconds
        #   GLib::Timeout.add(2000) { puts "Done!" }
        # @example Schedule a callback to run after 5 seconds
        #   GLib::Timeout.add_seconds(5) { puts "5 seconds later" }
        module Timeout
          extend Boundary

          # @param interval [Integer] milliseconds, including deferred zero
          # @return [Integer] owner-bound source ID; truthy callback results repeat
          def self.add(interval, &block)
            Gtk.session.schedule(self, :add, interval, &block)
          end

          # @param interval [Integer] seconds converted to bounded milliseconds
          # @return [Integer] owner-bound source ID
          def self.add_seconds(interval, &block)
            Gtk.session.refuse(self, :add_seconds) unless interval.is_a?(Integer)
            Gtk.session.schedule(self, :add_seconds, interval * 1000, &block)
          end
        end

        # Script-local idle scheduling that defers a callback onto the event loop queue.
        #
        # Idle callbacks run with the core dispatcher's 1ms fairness floor when no other
        # higher-priority callbacks are waiting.
        #
        # @example Schedule work to run as soon as the event loop is idle
        #   GLib::Idle.add { puts "Idle callback executed" }
        module Idle
          extend Boundary

          # Defers onto the owner queue with the core's 1ms fairness floor.
          # @return [Integer] cancellable source ID, never an inline callback result
          def self.add(&block)
            Gtk.session.schedule(self, :add, 0, &block)
          end
        end

        # Script-local utilities for managing scheduled callbacks.
        #
        # Source IDs are owner-bound and cannot be shared between scripts.
        #
        # @example Cancel a scheduled callback
        #   id = GLib::Timeout.add(5000) { puts "Will not run" }
        #   GLib::Source.remove(id)
        module Source
          extend Boundary

          # @param id [Integer] ID returned by this owner's scheduling call
          # @return [Boolean] false when already removed or finished
          def self.remove(id)
            Gtk.session.remove_source(self, id)
          end
        end
      end
    end
  end
end

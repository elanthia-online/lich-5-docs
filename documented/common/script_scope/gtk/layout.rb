# frozen_string_literal: true

# Namespace for the Lich scripting engine.
#
# Lich is a text client and automation framework for GemStone IV and DragonRealms
# that provides Ruby script execution and in-game event handling.
module Lich
  # Namespace for common scripting utilities shared across Lich.
  module Common
    # Namespace for objects and methods injected into script execution scope.
    module ScriptScope
      # Namespace for GTK+ GUI widget constants and configuration.
      module Gtk
        # Policy constants for GTK widget scrollbar visibility.
        #
        # @see Gtk::ScrolledWindow
        module PolicyType
          AUTOMATIC = :automatic
          ALWAYS = :always
          NEVER = :never
        end

        # Attachment option flags for GTK box layout widgets.
        #
        # These flags control how child widgets expand, shrink, and fill space within
        # a Gtk::Box or similar container. Flags can be combined bitwise.
        #
        # @see Gtk::Box#pack_start
        module AttachOptions
          EXPAND = 1
          SHRINK = 2
          FILL = 4
        end

        # Convenience alias for {AttachOptions::EXPAND}.
        EXPAND = AttachOptions::EXPAND
        # Convenience alias for {AttachOptions::FILL}.
        FILL = AttachOptions::FILL
      end
    end
  end
end

# Keep the legacy entry path and definition order; boot loads later class extensions.
require_relative 'layout/positioned'
require_relative 'layout/grid'
require_relative 'layout/scrolling'

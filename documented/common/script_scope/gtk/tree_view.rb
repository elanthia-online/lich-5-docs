# frozen_string_literal: true

# Root namespace for the Lich 5 scripting engine and all Lich-provided APIs.
module Lich
  # Namespace for common APIs and shared utilities available to all scripts.
  module Common
    # Namespace for APIs and components that are injected into the scope of running scripts.
    module ScriptScope
      # Namespace for GTK-based GUI widgets and their configuration options.
      module Gtk
        # Valid selection modes for tree view and list controls.
        #
        # @see SortType
        module SelectionMode
          NONE = :none
          SINGLE = :single
          BROWSE = :browse
          MULTIPLE = :multiple
        end

        # Valid sort orders for model-backed tree view and list controls.
        #
        # @see SelectionMode
        module SortType
          ASCENDING = :ascending
          DESCENDING = :descending
        end

        # Legacy constant alias for {SelectionMode::NONE}; use the module constant instead.
        SELECTION_NONE = SelectionMode::NONE
        # Legacy constant alias for {SelectionMode::SINGLE}; use the module constant instead.
        SELECTION_SINGLE = SelectionMode::SINGLE

        # Legacy spelling uses the same validated model sorting implementation.
        SORT_ASCENDING = SortType::ASCENDING
      end
    end
  end
end

# Keep the legacy entry path and definition order; boot loads later class extensions.
require_relative 'tree_view/renderers'
require_relative 'tree_view/column'
require_relative 'tree_view/selection'
require_relative 'tree_view/view'

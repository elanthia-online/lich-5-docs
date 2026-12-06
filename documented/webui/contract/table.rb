# frozen_string_literal: true

# Namespace for the Lich 5 scripting engine and utilities.
module Lich
  # Namespace for Lich 5 Web UI components and contracts.
  module WebUI
    # Defines contract specifications for Web UI components, including property
    # validation rules and event schemas used by the validator.
    module Contract
      module_function

      # Schema for a table column definition.
      #
      # A column specifies how data is displayed and interacted with in a table cell.
      # The key uniquely identifies the column; label is display text shown in headers.
      # Alignment, width, and tooltip control presentation; activatable/sortable/resizable
      # enable user interactions; editor allows cell editing; background and color_preview
      # provide visual styling.
      #
      # @return [Hash] frozen schema record with keys:
      #   - key [String] column identifier (required, must match IDENT pattern)
      #   - label [String] human-readable column header (required, SHORT length)
      #   - align [Symbol] cell text alignment; one of :start, :center, :end (default: :start)
      #   - width [Integer, nil] preferred column width in geometry units (optional)
      #   - min_width [Integer, nil] minimum width; 0–65536 (optional)
      #   - tooltip [String, nil] hover text with body_text formatting (optional)
      #   - activatable [Boolean] whether cells trigger row_activate events (default: false)
      #   - sortable [Boolean] whether column can be sorted (default: false)
      #   - resizable [Boolean] whether user can resize column (default: false)
      #   - expand [Boolean] whether column grows to fill available space (default: false)
      #   - editor [Symbol, nil] cell editor type (:text, :number, :checkbox, :select) (default: nil)
      #   - background [String, nil] RGBA color for cell background (optional)
      #   - color_preview [Hash, nil] color swatch dimensions; width and height 1–128px (optional)
      TABLE_COLUMN = record(
        key: property(IDENT, required: true), label: property(SHORT, required: true),
        align: property(enum(:start, :center, :end), default: 'start'), width: property(GEOMETRY),
        min_width: property(integer(min: 0, max: 65_536)), tooltip: property(string(:body_text)),
        activatable: property(BOOL, default: false),
        sortable: property(BOOL, default: false), resizable: property(BOOL, default: false), expand: property(BOOL, default: false),
        editor: property(scalar(:editor), default: nil),
        background: property(RGBA),
        color_preview: property(record(width: property(integer(min: 1, max: 128), required: true),
                                       height: property(integer(min: 1, max: 128), required: true)))
      ).freeze
      # Schema for a table row definition.
      #
      # A row holds cell data and state for a single table entry. The key uniquely
      # identifies the row across updates; parent establishes row hierarchy for expansion.
      # Cells map column keys to display values; sort_cells preserves numeric order when
      # formatting is applied. Cell state (disabled, foreground color) is tracked per cell.
      # Expanded state is viewer-scoped (client-managed) and not persisted to the model.
      #
      # @return [Hash] frozen schema record with keys:
      #   - key [String] row identifier (required, must match IDENT pattern)
      #   - parent [String, nil] key of parent row for hierarchical nesting (optional)
      #   - expanded [Boolean] whether row's children are visible (default: false, viewer-scoped)
      #   - cells [Hash] map of column keys to display values (required)
      #   - sort_cells [Hash, nil] map of column keys to values for numeric sorting (optional)
      #   - background_disabled [Array<String>] column keys with disabled background styling (optional)
      #   - cell_disabled [Array<String>] column keys whose cells are disabled (optional)
      #   - cell_foregrounds [Array<Hash>] per-cell foreground RGBA colors (optional); each element has:
      #     - column [String] column key (required)
      #     - color [String] RGBA color value (required)
      TABLE_ROW = record(
        key: property(IDENT, required: true), parent: property(IDENT),
        expanded: property(BOOL, default: false, scope: :viewer),
        cells: property(scalar(:cell_map), required: true),
        # Preserve numeric ordering when the visible cells include formatting.
        sort_cells: property(scalar(:cell_map)),
        background_disabled: property(array(IDENT, max: BOUNDS[:table_columns])),
        cell_disabled: property(array(IDENT, max: BOUNDS[:table_columns])),
        cell_foregrounds: property(array(record(column: property(IDENT, required: true),
                                                color: property(RGBA, required: true)), max: BOUNDS[:table_columns]))
      ).freeze

      # Schema for table component properties.
      #
      # Defines all configurable properties for a table widget, including structure
      # (columns and rows), behavior (scrolling, sorting, selection), appearance
      # (borders, grid lines, row height), and state tracking (cursor, selected rows).
      # Properties marked with scope: :viewer are managed by the client and not stored
      # in the model.
      #
      # @return [Hash] frozen schema with keys:
      #   - headers [Boolean, nil] whether column labels are displayed (optional)
      #   - expanded [Array<String>] row keys currently expanded (default: [], viewer-scoped)
      #   - cursor [Hash, nil] active cell position {row: String, column: String} (optional, viewer-scoped)
      #   - scrollable [Boolean] whether table scrolls for overflow (default: true)
      #   - wrap [Boolean, nil] whether single-line cells wrap or scroll horizontally (optional)
      #   - row_height [Integer, nil] fixed height per row in pixels; 1–geometry max (optional)
      #   - border_width [Integer, nil] table border thickness; 0–8 pixels (optional)
      #   - grid_lines [Symbol, nil] which grid lines to show; one of :none, :horizontal, :vertical, :both (optional)
      #   - sort_mode [Symbol] sorting behavior; one of :natural, :lexical, :model (default: :natural)
      #   - columns [Array<Hash>] column definitions (required, 1 or more up to table_columns bound)
      #   - rows [Array<Hash>] row data (required, up to table_rows bound)
      #   - selection [Symbol] row selection mode; one of :none, :single, :browse, :multi (default: :none)
      #   - selection_background [String, nil] RGBA color for selected rows (optional)
      #   - selected [Array<String>] row keys currently selected (default: [], viewer-scoped)
      #   - sortable [Boolean] whether columns can be sorted (default: false)
      #   - sort [Hash, nil] current sort state {column: String, direction: :asc | :desc} (optional, viewer-scoped)
      #   - max_height [Integer, nil] maximum table height in geometry units (optional)
      #   - transfer_group [String, nil] identifier for drag-and-drop grouping (optional)
      #   - search_column [String, nil] column key to search within (optional)
      #   - activation [Symbol] row activation mode; :single or :double click (default: :double)
      TABLE_PROPERTIES = {
        headers: property(BOOL),
        # Stable row IDs separate viewer interaction from positional model paths.
        expanded: property(array(IDENT, max: BOUNDS[:table_rows]), scope: :viewer),
        cursor: property(record(row: property(IDENT), column: property(IDENT)), scope: :viewer),
        scrollable: property(BOOL, default: true),
        # Single-line cells retain their natural width and scroll horizontally.
        # Omission preserves existing wrapping tables, including shim consumers.
        wrap: property(BOOL),
        row_height: property(integer(min: 1, max: BOUNDS[:geometry].end)),
        border_width: property(integer(min: 0, max: 8)),
        grid_lines: property(enum(:none, :horizontal, :vertical, :both)),
        sort_mode: property(enum(:natural, :lexical, :model), default: 'natural'),
        columns: property(array(TABLE_COLUMN, min: 1, max: BOUNDS[:table_columns]), required: true),
        rows: property(array(TABLE_ROW, max: BOUNDS[:table_rows]), required: true),
        selection: property(enum(:none, :single, :browse, :multi), default: 'none'),
        selection_background: property(RGBA),
        selected: property(array(IDENT, max: BOUNDS[:table_rows]), scope: :viewer),
        sortable: property(BOOL, default: false),
        sort: property(record(
                         column: property(IDENT, required: true), direction: property(enum(:asc, :desc), required: true)
                       ), scope: :viewer),
        max_height: property(GEOMETRY),
        transfer_group: property(IDENT),
        search_column: property(IDENT),
        activation: property(enum(:single, :double), default: 'double'),
      }.freeze

      # Schema for table component events.
      #
      # Defines all events that the table can emit in response to user interaction or
      # data changes. Terminal events (row_drop, row_activate) automatically refresh the
      # table. Structural events (row_toggle) modify the visible hierarchy. Other events
      # report state changes without triggering automatic refresh.
      #
      # @return [Hash] frozen schema with event keys:
      #   - column_activate [Hash] user clicked a column header {column: String}
      #   - row_drop [Hash] user dropped row(s) for reordering (terminal: true)
      #     {source: Integer (CID), row: String}
      #   - row_activate [Hash] user activated (clicked/double-clicked) row (terminal: true)
      #     {row: String, column: String or nil}
      #   - cursor_change [Hash] active cell moved; already visible in client
      #     {row: String, column: String or nil}
      #   - selection_change [Hash] selected rows changed; already visible in client
      #     {rows: Array<String>}
      #   - cell_edit [Hash] user edited a cell value (from table editor)
      #     {row: String, column: String, value: varies by editor type}
      #   - row_toggle [Hash] user expanded/collapsed row (structural: true)
      #     {row: String, expanded: Boolean}
      #   - sort_change [Hash] user changed sort column or direction
      #     {column: String, direction: :asc | :desc}
      TABLE_EVENTS = {
        column_activate: event(record(column: property(IDENT, required: true))),
        row_drop: event(record(source: property(CID, required: true), row: property(IDENT, required: true)), terminal: true),
        row_activate: event(record(row: property(IDENT, required: true), column: property(IDENT)), terminal: true),
        # Cursor and selection changes are already visible in the client. An
        # automatic refresh would invalidate the following activation (including
        # its one stale-generation retry). Callback-authored edits still refresh.
        cursor_change: event(record(row: property(IDENT, required: true), column: property(IDENT))),
        selection_change: event(record(rows: property(array(IDENT, max: BOUNDS[:table_rows]), required: true))),
        cell_edit: event(record(
                           row: property(IDENT, required: true), column: property(IDENT, required: true),
                           value: property(scalar(:editor_value), required: true)
                         )),
        row_toggle: event(record(
                            row: property(IDENT, required: true), expanded: property(BOOL, required: true)
                          ), structural: true),
        sort_change: event(record(
                             column: property(IDENT, required: true), direction: property(enum(:asc, :desc), required: true)
                           )),
      }.freeze

      # Supplies fresh table-editor field declarations to Validator.
      # Admission, normalization, errors, and cross-field checks stay on Validator.
      # @api private
      # @param editor_type [String, nil] normalized editor type
      # @return [Hash, nil] fields, or nil for an unsupported editor
      def table_editor_fields(editor_type)
        case editor_type
        when 'text'
          {
            type: property(enum(:text), required: true),
            max_length: property(integer(min: 1, max: 8192)),
          }
        when 'number'
          {
            type: property(enum(:number), required: true),
            min: property(ANY_NUMBER, required: true),
            max: property(ANY_NUMBER, required: true),
            step: property(ANY_NUMBER, default: 1),
          }
        when 'checkbox'
          { type: property(enum(:checkbox), required: true), disabled: property(BOOL, default: false) }
        when 'select'
          {
            type: property(enum(:select), required: true),
            options: property(OPTIONS, required: true),
            option_labels: property(BOOL, default: false),
          }
        else
          nil
        end
      end
    end
  end
end

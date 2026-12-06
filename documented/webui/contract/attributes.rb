# frozen_string_literal: true

# Namespace for the Lich 5 scripting engine and its subsystems.
module Lich
  # Namespace for WebUI contract definitions and schema validation.
  module WebUI
    # Schema definitions and attribute mappings for WebUI component contracts.
    #
    # Defines which attributes are applicable to each component type, their validation
    # schemas, presentation roles, and typography properties used by the front-end
    # client to render and validate component definitions.
    module Contract
      # Maps component types to their allowed attributes.
      #
      # Each component type (page, group, stack, etc.) is associated with a frozen array
      # of attribute names that may be applied to it. Attempting to set an attribute not
      # listed for a component type will fail validation.
      #
      # @return [Hash{Symbol => Array<Symbol>}] component type to applicable attribute names
      # @see ATTRIBUTE_SCHEMAS for validation rules of each attribute
      ATTRIBUTE_APPLICABILITY = {
        page: %i[key disabled width height min_height],
        group: %i[key tooltip disabled hidden align margin width height min_height tone],
        stack: %i[key tooltip disabled hidden align margin width height opacity],
        columns: %i[key disabled hidden align margin width height],
        grid: %i[key tooltip disabled hidden align margin width height],
        tabs: %i[key tooltip disabled hidden align margin width height],
        expander: %i[key tooltip disabled hidden align margin width height],
        split: %i[key disabled hidden align margin width height],
        overlay: %i[key disabled hidden align margin width height],
        scroll: %i[key tooltip disabled hidden align margin width height min_height],
        divider: %i[key hidden margin width tone],
        text: %i[key tooltip hidden align margin width height emphasis tone opacity],
        markdown: %i[key disabled hidden align margin width],
        log: %i[key tooltip hidden align margin width height],
        progress: %i[key tooltip hidden align margin width height tone],
        image: %i[key tooltip hidden align margin width height],
        button: %i[key tooltip disabled hidden align margin width min_height emphasis tone opacity],
        toggle: %i[key tooltip disabled hidden align margin width tone],
        checkbox: %i[key tooltip disabled hidden align margin width tone],
        radio: %i[key tooltip disabled hidden align margin width tone],
        radio_option: %i[key tooltip disabled hidden align margin width tone],
        text_input: %i[key tooltip disabled hidden align margin width tone sensitive],
        password_input: %i[key tooltip disabled hidden align margin width sensitive],
        textarea: %i[key tooltip disabled hidden align margin width height sensitive],
        number_input: %i[key tooltip disabled hidden align margin width tone sensitive],
        slider: %i[key tooltip disabled hidden align margin width tone],
        select: %i[key tooltip disabled hidden align margin width min_height tone sensitive],
        table: %i[key tooltip disabled hidden align margin width height min_height],
        dialog: %i[key width height min_height tone],
        composite: %i[key tooltip hidden align margin width height],
      }.freeze

      # Validation schemas for each attribute across all component types.
      #
      # Defines the shape and constraints of attribute values: data type, ranges,
      # allowed enumerations, and whether they are required. Used by the front-end
      # client to validate component definitions before rendering.
      #
      # @return [Hash{Symbol => Object}] attribute name to property schema
      # @see ATTRIBUTE_APPLICABILITY for which attributes apply to each component type
      ATTRIBUTE_SCHEMAS = {
        key: property(IDENT),
        tooltip: property(string(:body_text)),
        disabled: property(BOOL),
        hidden: property(BOOL),
        opacity: property(number(min: 0.0, max: 1.0)),
        align: property(enum(*ALIGNS)),
        margin: property(union(integer(min: 0, max: 512), record(
                                                            top: property(integer(min: 0, max: 512)),
                                                            right: property(integer(min: 0, max: 512)),
                                                            bottom: property(integer(min: 0, max: 512)),
                                                            left: property(integer(min: 0, max: 512))
                                                          ))),
        width: property(GEOMETRY),
        height: property(GEOMETRY),
        min_height: property(GEOMETRY),
        emphasis: property(enum(*EMPHASES)),
        tone: property(enum(*TONES)),
        sensitive: property(BOOL),
      }.freeze

      # Bounded presentation shapes, independent of component identity and labels.
      # Omission retains ordinary styling; no arbitrary CSS or class names are accepted.
      PRESENTATION_ROLES = {
        tabs: %i[inset].freeze,
        group: %i[record form].freeze,
        button: %i[record_primary record_secondary record_favorite refresh].freeze,
        toggle: %i[settings].freeze,
        columns: %i[form_choices].freeze,
        text: %i[form_hint].freeze,
      }.freeze

      # Schemas for accessibility attributes (a11y labels, descriptions, roles).
      #
      # Defines validation rules for ARIA-related attributes that enhance component
      # accessibility for screen readers and assistive technologies.
      #
      # @return [Hash{Symbol => Object}] accessibility attribute name to property schema
      ACCESSIBILITY_SCHEMAS = {
        a11y_label: property(SHORT),
        a11y_description: property(BODY),
        a11y_role: property(IDENT),
      }.freeze

      # Shared typography uses literal font properties and the bounded color shape.
      # Source markup is never forwarded to the browser.
      FONT_STYLE_PROPERTIES = {
        font_size: property(number(min: 6, max: 96)),
        font_unit: property(enum(:pt, :px), default: 'pt'),
        font_family: property(string(:identifier)),
        font_style: property(enum(:normal, :italic)),
      }.freeze
      # Schema for text styling: font properties and foreground/background colors.
      #
      # Combines all font styling properties with RGBA color fields to define the
      # complete appearance of rendered text. Used for markup fragments and styled
      # text components.
      #
      # @return [Hash{Symbol => Object}] text style property name to property schema
      # @see FONT_STYLE_PROPERTIES for font-only properties
      # @see TEXT_FRAGMENT for fragment-specific styling schema
      TEXT_STYLE_PROPERTIES = {
        **FONT_STYLE_PROPERTIES,
        foreground: property(RGBA), background: property(RGBA),
      }.freeze
      # Schema for a single text fragment with inline styling and formatting.
      #
      # Defines a text content block with optional emphasis, font properties, colors,
      # scale, underline, and letter spacing. Used to represent individual styled
      # portions within markdown and styled text components.
      #
      # @return [Object] record schema for a text fragment
      # @see TEXT_STYLE_PROPERTIES for the styling properties
      # @see EMPHASES for allowed emphasis values
      TEXT_FRAGMENT = record(
        content: property(BODY, required: true), emphasis: property(enum(*EMPHASES)),
        font_style: property(enum(:normal, :italic)), foreground: property(RGBA),
        scale: property(number(min: 0.5, max: 2)), underline: property(BOOL),
        font_size: property(number(min: 6, max: 96)), font_unit: property(enum(:pt, :px)),
        font_family: property(enum(:monospace, :'sans-serif', :serif)),
        font_weight: property(integer(min: 100, max: 1000)), letter_spacing: property(number(min: -16, max: 64))
      ).freeze
    end
  end
end

# frozen_string_literal: true

# Namespace for the Lich 5 scripting engine and its subsystems.
module Lich
  # Namespace for WebUI contract and shape definitions.
  module WebUI
    # Defines shape and contract builders for WebUI component validation.
    # Provides a declarative DSL for describing scalar types, collections, records,
    # unions, properties, and events that back WebUI widget schemas.
    module Contract
      module_function

      # Describes a scalar kind and its validator constraints.
      # @return [Hash] shape definition
      def scalar(kind, **constraints)
        { kind: kind, **constraints }
      end

      # Describes a string, optionally using a named contract length bound.
      # @return [Hash] shape definition
      def string(bound = nil, **constraints)
        scalar(:string, **({ bound: bound }.compact), **constraints)
      end

      # Describes an integer with optional inclusive limits.
      # @return [Hash] shape definition
      def integer(min: nil, max: nil, **constraints)
        scalar(:integer, **({ min: min, max: max }.compact), **constraints)
      end

      # Describes a finite number with optional inclusive limits.
      # @return [Hash] shape definition
      def number(min: nil, max: nil)
        scalar(:number, finite: true, **({ min: min, max: max }.compact))
      end

      # Describes string choices and integer choices with compatible string spellings.
      # @return [Hash] shape definition
      def enum(*values)
        scalar(:enum, values: values.flatten.flat_map { |value| value.is_a?(Integer) ? [value, value.to_s] : [value.to_s] })
      end

      # Describes an ordered collection with cardinality and item constraints.
      # @return [Hash] shape definition
      def array(items, min: 0, max: nil)
        scalar(:array, items: items, min: min, **({ max: max }.compact))
      end

      # Describes named fields; unknown fields are refused unless explicitly allowed.
      # With allow_extra: true, unknown fields are accepted and stripped from the result.
      # Supply fields as either a positional hash or keywords, never both.
      # @return [Hash] shape definition
      # @raise [ArgumentError] if fields are supplied twice
      def record(fields = nil, allow_extra: false, **field_keywords)
        raise ArgumentError, 'record fields supplied twice' if fields && !field_keywords.empty?

        scalar(:record, fields: fields || field_keywords, allow_extra: allow_extra)
      end

      # Describes alternatives accepted when any one shape validates.
      # @return [Hash] shape definition
      def union(*variants)
        scalar(:union, variants: variants)
      end

      # Describes property ownership, requiredness, and an optional default.
      # The sentinel distinguishes no default from an explicit nil default.
      # @return [Hash] property definition
      def property(shape, required: false, scope: :shared, default: :__none__)
        result = { shape: shape, required: required, scope: scope }
        result[:default] = default unless default == :__none__
        result
      end

      # Describes an event payload and its dispatch/lifecycle classification.
      # @return [Hash] event definition
      def event(payload = nil, terminal: false, lifecycle: false, structural: false, ordered: false)
        { payload: payload, terminal: terminal, lifecycle: lifecycle, structural: structural, ordered: ordered }
      end

      # A short text string shape.
      #
      # @return [Hash] shape definition for short text validation
      SHORT = string(:short_text).freeze
      # A body text string shape.
      #
      # @return [Hash] shape definition for body text validation
      BODY = string(:body_text).freeze
      # An identifier string shape constrained by the IDENTIFIER pattern.
      #
      # @return [Hash] shape definition for identifier validation
      # @see IDENTIFIER
      IDENT = string(:identifier, pattern: IDENTIFIER).freeze
      # A component ID string shape constrained by the CID_PATTERN.
      #
      # @return [Hash] shape definition for component ID validation
      # @see CID_PATTERN
      CID = string(:body_text, pattern: CID_PATTERN).freeze
      # A boolean shape.
      #
      # @return [Hash] shape definition for boolean validation
      BOOL = scalar(:boolean).freeze
      # A finite number shape with no bounds.
      #
      # @return [Hash] shape definition for finite number validation
      ANY_NUMBER = number.freeze
      # An integer shape bounded by the BOUNDS[:geometry] range.
      #
      # @return [Hash] shape definition for geometry dimension validation
      # @see BOUNDS
      GEOMETRY = integer(min: BOUNDS[:geometry].begin, max: BOUNDS[:geometry].end).freeze
      # A non-negative integer shape bounded by BOUNDS[:geometry].end for scroll pixels.
      #
      # @return [Hash] shape definition for scroll pixel distance validation
      # @see BOUNDS
      SCROLL_PIXELS = integer(min: 0, max: BOUNDS[:geometry].end).freeze

      # One shape for declarative facilities and imperative shim window state.
      PRESENTATION = record(
        always_on_top: property(BOOL), borderless: property(BOOL), hidden: property(BOOL), minimized: property(BOOL),
        minimized_revision: property(integer(min: 1, max: 2_147_483_647)),
        opacity: property(number(min: 0.1, max: 1.0)), scrollbars: property(BOOL)
      ).freeze

      # A record shape for a UI option with a value and label.
      #
      # @return [Hash] shape definition for option validation
      OPTION = record(
        value: property(string(:input_text), required: true),
        label: property(SHORT, required: true)
      ).freeze
      # An array shape for a collection of options bounded by BOUNDS[:collection].
      #
      # @return [Hash] shape definition for options array validation
      # @see OPTION
      # @see BOUNDS
      OPTIONS = array(OPTION, max: BOUNDS[:collection]).freeze

      # A record shape for a button definition with id, label, and optional variant.
      #
      # @return [Hash] shape definition for button definition validation
      BUTTON_DEF = record(
        id: property(IDENT, required: true),
        label: property(SHORT, required: true),
        variant: property(enum(:default, :primary, :danger), default: 'default')
      ).freeze

      # A record shape for an RGBA color with required r, g, b, and a channels.
      #
      # @return [Hash] shape definition for RGBA color validation
      RGBA = record(
        r: property(integer(min: 0, max: 255), required: true),
        g: property(integer(min: 0, max: 255), required: true),
        b: property(integer(min: 0, max: 255), required: true),
        a: property(number(min: 0.0, max: 1.0), required: true)
      ).freeze
    end
  end
end

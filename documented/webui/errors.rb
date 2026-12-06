# frozen_string_literal: true

# Namespace for Lich 5, a Ruby scripting engine for text-based games.
module Lich
  # WebUI contract and error handling for the Lich 5 scripting engine.
  module WebUI
    # Script failures contained per callback, matching the script runner's set.
    # SystemExit is handled apart (it stops the owner, never Lich) and fatal VM
    # exceptions outside this set keep propagating.
    CONTAINED_EXCEPTIONS = [ScriptError, NoMemoryError, SecurityError, SystemStackError, StandardError].freeze

    # Diagnostic formatting and sink isolation; labels never establish ownership.
    module Diagnostics
      # Preserves explicit owner IDs and truthy names, including an empty name.
      # @param owner [Object] lifecycle owner used only for diagnostic attribution
      # @return [Object] explicit ID/name, or class and object ID fallback
      def self.owner_label(owner)
        return owner.webui_owner_id if owner.respond_to?(:webui_owner_id)
        return owner.name if owner.respond_to?(:name) && owner.name

        "#{owner.class}:#{owner.object_id}"
      end

      # Keeps ordinary diagnostic-sink failures out of runtime control flow.
      # @param logger [#call] sink accepting level and message
      # @param level [Symbol] diagnostic severity
      # @param message [String] already formatted diagnostic text
      # @return [Object, nil] sink result, or nil after a StandardError
      def self.log(logger, level, message)
        logger.call(level, message)
      rescue StandardError
        nil
      end
    end

    # Base class for attributed WebUI contract failures.
    class Error < StandardError
      attr_reader :owner, :page_id, :cid, :field

      # Adds available owner, page, component, and field attribution to an error.
      # Context is diagnostic information, not authority supplied by a viewer.
      # @param message [String] failure description
      # @param owner [Object, nil] diagnostic owner label
      # @param page_id [String, nil] affected page
      # @param cid [String, nil] affected component
      # @param field [Object, nil] affected property or event field
      def initialize(message, owner: nil, page_id: nil, cid: nil, field: nil)
        @owner = owner
        @page_id = page_id
        @cid = cid
        @field = field
        attribution = [
          ("owner=#{owner}" if owner),
          ("page=#{page_id}" if page_id),
          ("cid=#{cid}" if cid),
          ("field=#{field}" if field),
        ].compact.join(' ')
        super(attribution.empty? ? message : "#{message} (#{attribution})")
      end
    end

    # Raised when a page already exists and cannot be created again.
    #
    # Inherits attribution context (owner, page_id, cid, field) from Error.
    class DuplicatePageError < Error; end
    # Raised when a component type is not recognized by the WebUI schema.
    #
    # Inherits attribution context (owner, page_id, cid, field) from Error.
    class UnknownTypeError < Error; end
    # Raised when a component property is not defined for its type.
    #
    # Inherits attribution context (owner, page_id, cid, field) from Error.
    class UnknownPropertyError < Error; end
    # Raised when an event is not supported by a component type.
    #
    # Inherits attribution context (owner, page_id, cid, field) from Error.
    class UnknownEventError < Error; end
    # Raised when a value or structure violates the WebUI schema constraints.
    #
    # Inherits attribution context (owner, page_id, cid, field) from Error.
    class SchemaViolationError < Error; end
    # Raised when a component, page, or other entity has an invalid or conflicting identity.
    #
    # Inherits attribution context (owner, page_id, cid, field) from Error.
    class IdentityError < Error; end
    # Raised when a protocol or schema version mismatch occurs.
    #
    # Inherits attribution context (owner, page_id, cid, field) from Error.
    class VersionError < Error; end
    # Raised when a viewer cannot be uniquely identified or is ambiguous.
    #
    # Inherits attribution context (owner, page_id, cid, field) from Error.
    class AmbiguousViewerError < Error; end
    # Raised when an unauthorized attempt is made to read a sensitive value.
    #
    # Inherits attribution context (owner, page_id, cid, field) from Error.
    class SensitiveReadError < Error; end
    # Raised when a sensitive value is accessed after being consumed.
    #
    # Inherits attribution context (owner, page_id, cid, field) from Error.
    class ConsumedSensitiveValueError < Error; end
  end
end

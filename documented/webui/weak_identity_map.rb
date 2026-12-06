# frozen_string_literal: true

# Namespace for the Lich scripting engine.
module Lich
  # Namespace for WebUI-related functionality.
  module WebUI
    # Non-owning identity bookkeeping. Callers must strongly own live payloads;
    # Ruby's WeakMap weakens values as well as keys. Never use this as storage.
    # @api private
    class WeakIdentityMap
      include Enumerable

      # Initializes a new weak identity map backed by ObjectSpace::WeakMap.
      #
      # @return [void]
      def initialize
        @entries = ObjectSpace::WeakMap.new
      end

      # Retrieves the value associated with the given key.
      #
      # @param key [Object] the key to look up
      # @return [Object, nil] the value if the key exists and the value remains alive, or nil
      def [](key) = @entries[key]

      # Associates the given value with the given key.
      #
      # @param key [Object] the key to store under
      # @param value [Object] the value to store
      # @return [Object] the value
      def []=(key, value)
        @entries[key] = value
      end

      # Removes the entry for the given key.
      #
      # @param key [Object] the key to delete
      # @return [Object, nil] the removed value, or nil if the key was not found
      def delete(key) = @entries.delete(key)
      # Returns whether the given key exists in the map.
      #
      # @param key [Object] the key to check
      # @return [Boolean] true if the key exists, false otherwise
      def key?(key) = @entries.key?(key)
      # Returns the number of entries currently in the map.
      #
      # @return [Integer] the entry count
      def size = @entries.size
      # Returns whether the map is empty.
      #
      # @return [Boolean] true if the map has no entries, false otherwise
      def empty? = size.zero?

      # Retrieves the value for the given key, raising KeyError if not found.
      #
      # @param key [Object] the key to look up
      # @return [Object] the value
      # @raise [KeyError] if the key does not exist
      def fetch(key)
        return self[key] if key?(key)
        raise KeyError, 'unknown weak identity'
      end

      # Enumeration holds each yielded key/value alive for that operation only.
      def each
        return enum_for(:each) unless block_given?
        @entries.each_pair { |key, value| yield key, value }
        self
      end
      alias each_pair each
      # Returns an array of all keys currently in the map.
      #
      # @return [Array<Object>] the keys
      def keys = map { |key, _value| key }
      # Returns an array of all values currently in the map.
      #
      # @return [Array<Object>] the values
      def values = map { |_key, value| value }
      # Iterates over each key in the map.
      #
      # @return [Enumerator, self] an Enumerator if no block is given, otherwise self
      def each_key(&block) = keys.each(&block)
      # Iterates over each value in the map.
      #
      # @return [Enumerator, self] an Enumerator if no block is given, otherwise self
      def each_value(&block) = values.each(&block)
    end
  end
end

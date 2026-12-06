# frozen_string_literal: true

require_relative 'accepted_gem_policy'
require_relative 'runtime_gem_contract'

module Lich
  # Pre-publication check of a proposed policy against supported client
  # declarations. It models the served package floors, never a host install.
  # Native activation and package dependency metadata need separate acceptance.
  class StartupPolicyCompatibility
    # Validates that a proposed gem policy is compatible with all supported client declarations.
    #
    # Checks that each client's startup gem groups can be satisfied by the packages
    # provided in the manifest. For each client, constructs the gem dependency graph,
    # resolves it against the manifest policy plan, and verifies that both the served
    # package floors and package minimums can supply a complete startup without gaps.
    # Raises if any client declaration is malformed or if any client's dependencies
    # cannot be satisfied.
    #
    # @param manifest_bytes [String] serialized manifest data passed to DependencyRecovery
    # @param clients [Array<Hash>] supported client declarations, each containing:
    #   - 'id' [String] unique non-empty client identifier
    #   - 'groups' [Array<String>] non-empty startup gem groups to validate
    #   - 'gemfile' [String] path or content of Gemfile to parse
    #   - 'lich_version' [String, nil] optional Lich version for recovery
    # @return [Hash] mapping of client IDs to sorted arrays of root gem names
    # @example Validate clients against a manifest
    #   StartupPolicyCompatibility.verify!(
    #     manifest_bytes: policy_data,
    #     clients: [
    #       { 'id' => 'gs4', 'groups' => ['startup'], 'gemfile' => 'Gemfile', 'lich_version' => '5.0' },
    #       { 'id' => 'dr', 'groups' => ['startup'], 'gemfile' => 'Gemfile', 'lich_version' => '5.0' }
    #     ]
    #   ) #=> { 'gs4' => ['gem_a', 'gem_b'], 'dr' => ['gem_c'] }
    # @raise [ArgumentError] if clients is not a non-empty array of Hashes, if client IDs are not unique non-empty strings, if groups is not a non-empty array of strings
    # @raise [AcceptedGemPolicy::PolicyError] if any client cannot be validated, with the client ID and error message
    def self.verify!(manifest_bytes:, clients:)
      raise ArgumentError, 'supported clients must be a nonempty array' unless clients.is_a?(Array) && !clients.empty? && clients.all? { |client| client.is_a?(Hash) }
      names = clients.map { |client| client.fetch('id') }
      raise ArgumentError, 'supported client IDs must be unique nonempty strings' unless names.all? { |name| name.is_a?(String) && !name.empty? } && names.uniq == names

      clients.to_h do |client|
        groups = client.fetch('groups')
        raise ArgumentError, 'startup groups must be an explicit nonempty array of strings' unless groups.is_a?(Array) && !groups.empty? && groups.all? { |group| group.is_a?(String) }
        reader = RuntimeGemContract.new(gemfile: client.fetch('gemfile'), groups: groups)
        dependencies = reader.roots.map { |name, requirements| Gem::Dependency.new(name, *requirements) }
        recovery = DependencyRecovery.new(http_get: ->(_url) { manifest_bytes }, lich_version: client['lich_version'])
        plan = recovery.policy_plan(dependencies.map(&:name))
        raise AcceptedGemPolicy::InvalidPolicyError, plan.error unless plan.success?
        supplied = AcceptedGemPolicy.supplied_gems(plan.target)
        # Startup accepts any installed version from a package's minimum up,
        # so both the accepted versions and the minimums must start cleanly.
        { 'version' => 'served package floors', 'minimum' => 'served package minimums' }.each do |tuple, label|
          available = supplied.to_h { |name, entry| [name, specification(name, entry.fetch('version'), 'ruby', entry.fetch('dependencies', {}))] }
          plan.units.each do |unit|
            unit.fetch('packages').each do |package|
              platform = package.fetch('filename').end_with?("-#{plan.target.fetch('platform')}.gem") ? plan.target.fetch('platform') : 'ruby'
              version = tuple == 'minimum' ? RecoveryUnitPolicy.package_minimum(package) : package.fetch('version')
              available[package.fetch('name')] = specification(package.fetch('name'), version, platform)
            end
          end
          # Judge as a start on the inventory's Ruby (the one the build ships),
          # never the host's. Every supplied gem is modelled at exactly its
          # floor, so the host Ruby cannot relax a floor here; what it would
          # change is minimum_ruby_version, which would fail a valid minimum
          # whenever this check runs on an older host Ruby.
          policy = AcceptedGemPolicy.new(recovery: recovery, find_specs: ->(name) { available.key?(name) ? [available.fetch(name)] : [] }, loaded_specs: {},
                                         ruby_version: plan.target.dig('contract', 'ruby_inventory', 'ruby_version') || RUBY_VERSION)
          check = policy.check(dependencies)
          raise AcceptedGemPolicy::CoverageError, "#{label} cannot supply a complete startup" unless check.needed.empty?
        end
        [client.fetch('id'), reader.roots.keys.sort]
      rescue AcceptedGemPolicy::Error, RuntimeGemContract::Error, KeyError, TypeError, ArgumentError => e
        raise AcceptedGemPolicy::PolicyError, "supported client #{client.fetch('id', '(missing ID)')}: #{e.message}"
      end
    end

    # Constructs a Gem::Specification with the given metadata and runtime dependencies.
    #
    # Factory method used internally to build synthetic gem specifications from policy
    # data for validation. The specification is not persisted and exists only for
    # dependency resolution within the current verification context.
    #
    # @param name [String] gem name
    # @param version [String, Gem::Version] gem version
    # @param platform [String] platform identifier, typically 'ruby' or a platform triple like 'x86_64-linux'
    # @param dependencies [Hash] optional map of child gem names to version requirement strings or arrays thereof; defaults to {}
    # @return [Gem::Specification] a new specification with the given metadata
    # @example Create a specification for validation
    #   StartupPolicyCompatibility.send(:specification, 'json', '2.6.0', 'ruby', { 'rake' => '~> 10.0' })
    # @api private
    def self.specification(name, version, platform, dependencies = {})
      Gem::Specification.new do |spec|
        spec.name = name
        spec.version = version
        spec.platform = platform
        dependencies.each { |child, requirements| spec.add_runtime_dependency(child, *Array(requirements)) }
      end
    end
    private_class_method :specification
  end
end

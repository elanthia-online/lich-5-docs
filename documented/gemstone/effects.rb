# Namespace for Lich 5, a Ruby scripting engine for GemStone IV and DragonRealms.
module Lich
  # Namespace for GemStone IV-specific functionality.
  module Gemstone
    # Namespace for active effect and buff management.
    #
    # Provides registries for spells, buffs, debuffs, and cooldowns with methods
    # to query expiration times and display active effects.
    module Effects
      # Tracks active effects from a game dialog with thread-safe access patterns.
      #
      # Wraps a live Hash maintained by the XML parser, providing safe iteration,
      # expiration queries, and name lookups for progress bars. Includes Enumerable
      # to support standard iteration methods.
      class Registry
        include Enumerable

        # Creates a registry for a named game dialog.
        #
        # @param dialog [String] the dialog name (e.g. "Active Spells", "Buffs")
        def initialize(dialog)
          @dialog = dialog
        end

        # A snapshot of the dialog's effects. The XML parser thread writes the
        # live Hash, and adding a key to a Hash while another thread iterates
        # it raises in the thread doing the adding: the parser, not the script.
        # Iterating a copy keeps a script's scan from breaking the parser.
        #
        # @return [Hash{String, Integer => Time}] effect name or id => expiry
        def to_h
          live.dup
        end

        # The dialog's progress bar id => text. Unlike {#to_h}, two effects
        # sharing one name keep separate entries here, and the id is the
        # game's bar id, which is not always a Lich spell number.
        #
        # @return [Hash{Integer => String}]
        def names
          XMLData.dialog_names.fetch(@dialog, {}).dup
        end

        # Iterates over a snapshot of active effects.
        #
        # Yields each effect name or ID and its expiration time. Uses {#to_h} to
        # avoid breaking the XML parser thread when iterating.
        #
        # @yield [effect, expiry] once per active effect
        # @yieldparam effect [String, Integer] the effect name or ID
        # @yieldparam expiry [Time] when the effect expires
        # @return [Enumerator, void] the enumerator if no block given
        def each()
          to_h.each { |k, v| yield(k, v) }
        end

        # Returns the expiration time of an effect by name, ID, or pattern.
        #
        # If the effect is active, returns its expiry Time. If a Regexp is given,
        # matches against effect names and IDs (as strings). Returns 0 (sentinel) if
        # the effect is not found or already expired.
        #
        # @param effect [String, Integer, Regexp] the effect name, game bar ID, or pattern
        # @return [Time, Integer] the expiry Time, or 0 if not found/expired
        # @example
        #   # Get expiration of a spell by number
        #   Effects::Spells.expiration(201) #=> 2024-01-15 14:30:22 -0500
        # @example
        #   # Find expiration of an effect by pattern
        #   Effects::Spells.expiration(/Cure/) #=> 2024-01-15 14:35:00 -0500
        def expiration(effect)
          if effect.is_a?(Regexp)
            (to_h.find { |k, _v| k.to_s =~ effect } || [nil, 0])[1]
          else
            # a single lookup does not iterate, so it can read the live Hash
            live.fetch(effect, 0)
          end
        end

        # Checks whether an effect is currently active.
        #
        # Returns true if the effect exists and its expiration time is in the future.
        #
        # @param effect [String, Integer, Regexp] the effect name, game bar ID, or pattern
        # @return [Boolean] true if the effect is active, false otherwise
        # @example
        #   Effects::Spells.active?(201) #=> true
        # @example
        #   Effects::Buffs.active?(/Haste/) #=> false
        def active?(effect)
          expiration(effect).to_f > Time.now.to_f
        end

        # Returns the remaining duration of an effect in minutes.
        #
        # If the effect is active, returns the number of minutes until expiry as a
        # Float. Returns 0 (sentinel) if the effect is not found or already expired.
        #
        # @param effect [String, Integer, Regexp] the effect name, game bar ID, or pattern
        # @return [Float, Integer] minutes remaining, or 0 if not found/expired
        # @example
        #   Effects::Spells.time_left(201) #=> 42.5
        def time_left(effect)
          if expiration(effect) != 0
            ((expiration(effect) - Time.now) / 60.to_f)
          else
            expiration(effect)
          end
        end

        private

        # The parser's own Hash for this dialog. Never iterate it; see {#to_h}.
        def live
          XMLData.dialogs.fetch(@dialog, {})
        end
      end

      Spells    = Registry.new("Active Spells")
      Buffs     = Registry.new("Buffs")
      Debuffs   = Registry.new("Debuffs")
      Cooldowns = Registry.new("Cooldowns")

      # Displays all active effects (spells, cooldowns, buffs, debuffs) and uncast spells in a table.
      #
      # Uses Terminal::Table to format a sortable summary organized by type. Includes
      # spell circle information when available, and falls back to the spell list when
      # bar names are not provided by the game.
      #
      # @return [void]
      def self.display
        effect_out = Terminal::Table.new :headings => ["ID", "Type", "Name", "Duration"]
        titles = ["Spells", "Cooldowns", "Buffs", "Debuffs"]
        existing_spell_nums = []
        active_spells = Spell.active
        active_spells.each { |s| existing_spell_nums << s.num }
        circle = nil
        [Effects::Spells, Effects::Cooldowns, Effects::Buffs, Effects::Debuffs].each { |effect|
          title = titles.shift
          id_effects = effect.to_h.select { |k, _v| k.is_a?(Integer) }
          text_effects = effect.to_h.reject { |k, _v| k.is_a?(Integer) }
          # The parser records each bar's text by id. Failing that, names and
          # ids pair up by position only when every effect has its own name:
          # spell names disabled leaves no names, and two effects sharing a
          # name (two Sword Hymns) share one name key. Then the spell list is
          # the last resort, and the bar id is not always a spell number.
          names = effect.names
          positional = id_effects.length == text_effects.length ? text_effects.keys : []
          if id_effects.length == 0
            effect_out.add_row ["", title, "No #{title.downcase} found!", ""]
          else
            id_effects.each_with_index { |(sn, end_time), i|
              stext = names[sn] || positional[i] || Spell[sn]&.name || sn.to_s
              duration = ((end_time - Time.now) / 60.to_f)
              if duration < 0
                next
              elsif duration > 86400
                duration = "Indefinite"
              else
                duration = duration.as_time
              end
              if Spell[sn]&.circlename && circle != Spell[sn].circlename && title == 'Spells'
                circle = Spell[sn].circlename
              end
              effect_out.add_row [sn, title, stext, duration]
              existing_spell_nums.delete_if { |s| Spell[s].name =~ /#{Regexp.escape(stext)}/ || stext =~ /#{Regexp.escape(Spell[s].name)}/ || s == sn }
            }
          end
          effect_out.add_separator unless title == 'Debuffs' && existing_spell_nums.empty?
        }
        existing_spell_nums.each { |sn|
          effect_out.add_row [sn, "Other", Spell[sn].name, (Spell[sn].timeleft.as_time)]
        }
        Lich::Messaging.mono(effect_out.to_s)
      end
    end
  end
end

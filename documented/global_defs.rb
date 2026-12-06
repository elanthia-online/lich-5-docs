# global_defs carveout for lich5
# this needs to be broken up even more - OSXLich-Doug (2022-04-13)
# rubocop changes and DR toplevel command handling (2023-06-28)
# sadly adding global level script methods (2024-06-12)

require_relative 'common/move'
require_relative 'common/wait_response'

# Sentinel constants for dependency.lic gating.
# When these are defined, dependency.lic skips its inline versions.
module Lich
  # Namespace for Lich 5 core functionality and shared utilities.
  module Common
    CORE_GET_SETTINGS = true
    CORE_SCRIPT_LOADER = true
    CORE_PARSE_ARGS = true
    CORE_AUTOSTART = true
  end
end

# added 2024

# Starts a script with optional command-line arguments and flags.
#
# @param script_name [String] the name of the script to start
# @param cli_vars [Array<String>] command-line arguments, joined with spaces
# @param flags [Hash, Boolean] options passed to Script.start; true is shorthand for {:quiet => true}
# @return [void]
def start_script(script_name, cli_vars = [], flags = Hash.new)
  if flags == true
    flags = { :quiet => true }
  end
  Script.start(script_name, cli_vars.join(' '), flags)
end

# Starts multiple scripts sequentially with a brief pause between each.
#
# @param script_names [String, Array<String>] one or more script names
# @return [void]
def start_scripts(*script_names)
  script_names.flatten.each { |script_name|
    start_script(script_name)
    sleep 0.02
  }
end

# Starts a script with the :force flag set, overriding any checks.
#
# @param script_name [String] the name of the script to start
# @param cli_vars [Array<String>] command-line arguments, joined with spaces
# @param flags [Hash] options passed to Script.start; :force will be added
# @return [void]
def force_start_script(script_name, cli_vars = [], flags = {})
  flags = Hash.new unless flags.is_a?(Hash)
  flags[:force] = true
  start_script(script_name, cli_vars, flags)
end

# Starts scripts that exist and aren't already running.
# Waits briefly for each script to initialize before continuing.
# Replaces dependency.lic's custom_require lambda.
#
# @param script_names [String, Array<String>] script name(s) to start
# @return [void]
def start_scripts_if_available(script_names)
  script_names = [script_names].flatten.compact
  return if script_names.empty?

  script_names.each do |script_name|
    next if Script.running?(script_name)
    next unless Script.exists?(script_name)

    start_script(script_name)
    pause 0.05
    snapshot = Time.now
    until !Script.running?(script_name) || Time.now - snapshot > 0.25
      pause 0.05
    end
  end
end

# Returns character settings from YAML profiles.
# Lazy-initializes $setupfiles on first call.
#
# @param character_suffixes [Array<String>] additional profile suffixes to load
# @return [OpenStruct] merged and transformed settings
def get_settings(character_suffixes = [])
  $setupfiles ||= Lich::Common::SetupFiles.new
  $setupfiles.get_settings(character_suffixes)
end

# Returns data from a base-{type}.yaml file (e.g. 'spells', 'town', 'items').
# Lazy-initializes $setupfiles on first call.
#
# @param type [String] the data file type (e.g. 'spells', 'town', 'items')
# @return [OpenStruct] data from base-{type}.yaml
def get_data(type)
  $setupfiles ||= Lich::Common::SetupFiles.new
  $setupfiles.get_data(type)
end

# Parses script arguments against definition patterns.
# Delegates to Lich::Common::ArgParser.
#
# @param defn [Array<Array<Hash>>] argument definition sets
# @param flex_args [Boolean] whether to allow unmatched args
# @return [OpenStruct] matched arguments, or exits with help
def parse_args(defn, flex_args = false)
  Lich::Common::ArgParser.new.parse_args(defn, flex_args)
end

# Displays help/usage information for a script's arguments.
# Delegates to Lich::Common::ArgParser.
#
# @param defn [Array<Array<Hash>>] argument definition sets
def display_args(defn)
  Lich::Common::ArgParser.new.display_args(defn)
end

# Registers a code block to execute when the calling script exits.
#
# @yieldreturn [void]
# @return [void]
# @see #undo_before_dying
def before_dying(&code)
  Script.at_exit(&code)
end

# Clears all exit handlers registered with before_dying.
#
# @return [void]
def undo_before_dying
  Script.clear_exit_procs
end

# Exits the calling script immediately.
#
# @return [void]
def abort!
  Script.exit!
end

# Stops one or more running scripts by name pattern.
#
# Matches script names case-insensitively by prefix. The calling script cannot
# stop itself via exact name match; it will exit instead. Reports the action
# via respond for each target found.
#
# @param target_names [String] one or more script name prefixes to match
# @return [false] if no scripts matched the patterns
# @return [Integer] the number of scripts stopped
# @example
#   stop_script('util') # stops first script with name starting with 'util'
#   stop_script('heal', 'buff') # stops matching scripts for both patterns
def stop_script(*target_names)
  numkilled = 0
  target_names.each { |target_name|
    condemned = Script.list.find { |s_sock| s_sock.name =~ /^#{target_name}/i }
    if condemned.nil?
      respond("--- Lich: '#{Script.current}' tried to stop '#{target_name}', but it isn't running!")
    else
      if condemned.name =~ /^#{Script.current.name}$/i
        exit
      end
      condemned.kill
      respond("--- Lich: '#{condemned}' has been stopped by #{Script.current}.")
      numkilled += 1
    end
  }
  if numkilled == 0
    return false
  else
    return numkilled
  end
end

# Checks whether one or more scripts are currently running.
#
# Searches both active and hidden scripts. With no exact_match, matches by
# prefix; with exact_match: true, requires the full script name.
#
# @param snames [String] one or more script names or prefixes to check
# @param exact_match [Boolean] if true, require exact name match; default is prefix match
# @return [Boolean] true only if all named scripts are running
# @example
#   running?('heal') #=> true if any script starts with 'heal'
#   running?('heal', 'buff', exact_match: true) #=> true only if 'heal' and 'buff' both exist exactly
def running?(*snames, exact_match: false)
  if exact_match
    snames.each { |checking| (return false) unless (Script.running.find { |lscr| lscr.name =~ /^#{checking}$/i } || Script.hidden.find { |lscr| lscr.name =~ /^#{checking}$/i }) }
  else
    snames.each { |checking| (return false) unless (Script.running.find { |lscr| lscr.name =~ /^#{checking}$/i } || Script.running.find { |lscr| lscr.name =~ /^#{checking}/i } || Script.hidden.find { |lscr| lscr.name =~ /^#{checking}$/i } || Script.hidden.find { |lscr| lscr.name =~ /^#{checking}/i }) }
  end
  true
end

# Starts an ExecScript with command data and options.
#
# @param cmd_data [String, Array] the command(s) to execute
# @param options [Hash] options passed to ExecScript.start
# @return [void]
def start_exec_script(cmd_data, options = Hash.new)
  ExecScript.start(cmd_data, options)
end

# prior to 2024
def hide_me
  Script.current.hidden = !Script.current.hidden
end

# Toggles the calling script's immunity to ;kill all.
#
# @return [Boolean] the new state
# @api private
def no_kill_all
  script = Script.current
  script.no_kill_all = !script.no_kill_all
end

# Toggles the calling script's immunity to ;pause all.
#
# @return [Boolean] the new state
# @api private
def no_pause_all
  script = Script.current
  script.no_pause_all = !script.no_pause_all
end

# Toggles whether the calling script receives the upstream (input from client to game).
#
# @return [Boolean, nil] the new state, or nil if the calling script cannot be identified
# @api private
def toggle_upstream
  unless (script = Script.current) then echo 'toggle_upstream: cannot identify calling script.'; return nil; end
  script.want_upstream = !script.want_upstream
end

# Toggles script output silencing for the calling script.
#
# Returns true and logs a warning if a safe script attempts this. Safe scripts
# cannot silence themselves.
#
# @return [Boolean, nil] true if already silent or silencing is disallowed, false if toggled successfully, nil if script cannot be identified
# @api private
def silence_me
  unless (script = Script.current) then echo 'silence_me: cannot identify calling script.'; return nil; end
  if script.safe? then echo("WARNING: 'safe' script attempted to silence itself.  Ignoring the request.")
                       sleep 1
                       return true
  end
  script.silent = !script.silent
end

# Toggles echo filtering for the calling script's output.
#
# @return [Boolean, nil] the new echo state, or nil if the calling script cannot be identified
# @api private
def toggle_echo
  unless (script = Script.current) then respond('--- toggle_echo: Unable to identify calling script.'); return nil; end
  script.no_echo = !script.no_echo
end

# Enables echo for the calling script's output.
#
# @return [Boolean, nil] false (echo is now on), or nil if the calling script cannot be identified
# @api private
def echo_on
  unless (script = Script.current) then respond('--- echo_on: Unable to identify calling script.'); return nil; end
  script.no_echo = false
end

# Disables echo for the calling script's output.
#
# @return [Boolean, nil] true (echo is now off), or nil if the calling script cannot be identified
# @api private
def echo_off
  unless (script = Script.current) then respond('--- echo_off: Unable to identify calling script.'); return nil; end
  script.no_echo = true
end

# Waits for and returns a single line from the upstream (client input).
#
# The calling script must have requested the upstream via toggle_upstream, or
# this method echoes a warning and returns false to prevent a permanent hang.
#
# @return [String] a line of upstream input
# @return [false] if the script has not requested the upstream
# @return [nil] if the calling script cannot be identified
# @api private
def upstream_get
  unless (script = Script.current) then echo 'upstream_get: cannot identify calling script.'; return nil; end
  unless script.want_upstream
    echo("This script wants to listen to the upstream, but it isn't set as receiving the upstream! This will cause a permanent hang, aborting (ask for the upstream with 'toggle_upstream' in the script)")
    sleep 0.3
    return false
  end
  script.upstream_gets
end

# Non-blocking check for upstream (client input) availability.
#
# The calling script must have requested the upstream via toggle_upstream, or
# this method echoes a warning and returns false to prevent a permanent hang.
#
# @return [String, nil] a line of upstream input if available, nil otherwise
# @return [false] if the script has not requested the upstream
# @api private
def upstream_get?
  unless (script = Script.current) then echo 'upstream_get: cannot identify calling script.'; return nil; end
  unless script.want_upstream
    echo("This script wants to listen to the upstream, but it isn't set as receiving the upstream! This will cause a permanent hang, aborting (ask for the upstream with 'toggle_upstream' in the script)")
    return false
  end
  script.upstream_gets?
end

# Sends one or more messages to the game output, prefixed with the calling script's name.
#
# Respects the calling script's echo filtering (no_echo flag). Format is
# "[script_name: message]". If no script can be identified, uses
# "[(unknown script): message]".
#
# @param messages [String] one or more messages to output
# @return [nil]
# @example
#   echo "Healing complete"
#   # responds: [heal: Healing complete]
def echo(*messages)
  respond if messages.empty?
  if (script = Script.current)
    unless script.no_echo
      messages.each { |message| respond("[#{script.custom? ? 'custom/' : ''}#{script.name}: #{message.to_s.chomp}]") }
    end
  else
    messages.each { |message| respond("[(unknown script): #{message.to_s.chomp}]") }
  end
  nil
end

# Sends one or more messages to the game output without XML escaping.
#
# Like echo but preserves frontend markup. Respects the calling script's
# echo filtering and uses the same prefix format.
#
# @param messages [String] one or more messages to output, may contain markup
# @return [nil]
# @api private
def _echo(*messages)
  _respond if messages.empty?
  if (script = Script.current)
    unless script.no_echo
      messages.each { |message| _respond("[#{script.custom? ? 'custom/' : ''}#{script.name}: #{message.to_s.chomp}]") }
    end
  else
    messages.each { |message| _respond("[(unknown script): #{message.to_s.chomp}]") }
  end
  nil
end

# Jumps to a label within the calling script.
#
# Sets the jump target and raises Lich::Common::Script::JUMP to unwind the stack.
# The script engine catches the exception and resumes at the target label.
#
# @param label [String, Symbol] the target label
# @return [void]
# @raise [Lich::Common::Script::JUMP] always (caught by script engine)
# @api private
def goto(label)
  Script.current.jump_label = label.to_s
  raise Lich::Common::Script::JUMP
end

def pause_script(*names)
  names.flatten!
  if names.empty?
    Script.current.pause
    Script.current
  else
    names.each { |scr|
      fnd = Script.list.find { |nm| nm.name =~ /^#{scr}/i }
      fnd.pause unless (fnd.paused || fnd.nil?)
    }
  end
end

# Unpauses one or more paused scripts by name pattern.
#
# Finds scripts matching the given name prefixes (case-insensitive) and
# unpauses any that are paused. Has no effect on running or stopped scripts.
#
# @param names [String] one or more script name prefixes
# @return [void]
# @api private
def unpause_script(*names)
  names.flatten!
  names.each { |scr|
    fnd = Script.list.find { |nm| nm.name =~ /^#{scr}/i }
    fnd.unpause if (fnd.paused and not fnd.nil?)
  }
end

# Sets the injury display mode to 2 (full details) if it is not already set.
#
# Sends the command '_injury 2' and waits up to 7.5 seconds for the mode to take effect.
#
# @return [void]
# @api private
def fix_injury_mode
  unless XMLData.injury_mode == 2
    Game._puts '_injury 2'
    150.times { sleep 0.05; break if XMLData.injury_mode == 2 }
  end
end

# Toggles the hidden state of one or more running scripts by exact name.
#
# Scripts are matched exactly (case-sensitive on the name field). Toggling
# hides a visible script or unhides a hidden one.
#
# @param args [String] one or more script names (exact match)
# @return [void]
# @api private
def hide_script(*args)
  args.flatten!
  args.each { |name|
    if (script = Script.running.find { |scr| scr.name == name })
      script.hidden = !script.hidden
    end
  }
end

# Parses a comma-separated string into an array.
#
# Delegates to String#split_as_list for game-aware list parsing.
#
# @param string [String] a comma-delimited list
# @return [Array<String>] the parsed items
def parse_list(string)
  string.split_as_list
end

# Blocks until roundtime expires, then sleeps for the calculated remainder.
#
# This is the legacy blocking wait: waits until XMLData.roundtime_end passes,
# then sleeps by the amount checkrt reports. For the newer bounded contract with
# timeouts and interrupts, see waitrt?.
#
# @return [void]
def waitrt
  wait_until { (XMLData.roundtime_end.to_f - Time.now.to_f + XMLData.server_time_offset.to_f) > 0 }
  Script.execution_sleep checkrt
end

# Blocks until cast roundtime expires, then sleeps for the calculated remainder.
#
# This is the legacy blocking wait for cast (soft) roundtime. For the newer
# bounded contract with timeouts and interrupts, see waitcastrt?.
#
# @return [void]
def waitcastrt
  wait_until { (XMLData.cast_roundtime_end.to_f - Time.now.to_f + XMLData.server_time_offset.to_f) > 0 }
  Script.execution_sleep checkcastrt
end

# Returns the remaining roundtime in seconds.
#
# Accounts for server time offset. Returns 0 if no roundtime remains.
#
# @return [Float] seconds of roundtime remaining, never negative
def checkrt
  [0, XMLData.roundtime_end.to_f - Time.now.to_f + XMLData.server_time_offset.to_f].max
end

# Returns the remaining cast roundtime in seconds.
#
# Accounts for server time offset. Returns 0 if no cast roundtime remains.
#
# @return [Float] seconds of cast roundtime remaining, never negative
def checkcastrt
  [0, XMLData.cast_roundtime_end.to_f - Time.now.to_f + XMLData.server_time_offset.to_f].max
end

# Waits out hard roundtime.
#
# With no options this is the legacy call, unchanged for every existing
# caller: one sleep, then report whether roundtime REMAINS. Passing an
# option opts into the bounded contract: poll in tenth-of-a-second slices,
# stop early on +interrupt+ or +cap+, and report whether there was
# roundtime to wait out when the call began.
#
# @param interrupt [#call, nil] checked each slice; true ends the wait early
# @param cap [Numeric, nil] the longest wait allowed, in seconds
# @return [Boolean] bounded: whether there was roundtime to wait out;
#   legacy (no options): whether roundtime remains after the sleep
def waitrt?(interrupt: nil, cap: nil)
  if interrupt.nil? && cap.nil?
    Script.execution_sleep checkrt
    return checkrt > 0.0
  end

  had_rt = checkrt > 0.0
  stop_at = cap ? Time.now + cap : nil
  while checkrt > 0.0
    return had_rt if interrupt && interrupt.call
    return had_rt if stop_at && Time.now >= stop_at

    Script.execution_sleep([checkrt, 0.1].min)
  end
  had_rt
end

# Waits out cast (soft) roundtime; see {waitrt?} for the two contracts.
#
# @param interrupt [#call, nil] checked each slice; true ends the wait early
# @param cap [Numeric, nil] the longest wait allowed, in seconds
# @return [Boolean] bounded: whether there was cast roundtime to wait out;
#   legacy (no options): whether there was cast roundtime to sleep on
def waitcastrt?(interrupt: nil, cap: nil)
  if interrupt.nil? && cap.nil?
    current_castrt = checkcastrt
    if current_castrt.to_f > 0.0
      Script.execution_sleep(current_castrt)
      return true
    else
      return false
    end
  end

  had_rt = checkcastrt.to_f > 0.0
  stop_at = cap ? Time.now + cap : nil
  while checkcastrt.to_f > 0.0
    return had_rt if interrupt && interrupt.call
    return had_rt if stop_at && Time.now >= stop_at

    Script.execution_sleep([checkcastrt.to_f, 0.1].min)
  end
  had_rt
end

# Checks whether the character is poisoned.
#
# @return [Boolean] true if the poison icon is active
def checkpoison
  XMLData.indicator['IconPOISONED'] == 'y'
end

# Checks whether the character has a disease.
#
# @return [Boolean] true if the disease icon is active
def checkdisease
  XMLData.indicator['IconDISEASED'] == 'y'
end

# Checks whether the character is sitting.
#
# @return [Boolean] true if the sitting icon is active
def checksitting
  XMLData.indicator['IconSITTING'] == 'y'
end

# Checks whether the character is kneeling.
#
# @return [Boolean] true if the kneeling icon is active
def checkkneeling
  XMLData.indicator['IconKNEELING'] == 'y'
end

# Checks whether the character is stunned.
#
# @return [Boolean] true if the stunned icon is active
def checkstunned
  XMLData.indicator['IconSTUNNED'] == 'y'
end

# Checks whether the character is bleeding.
#
# @return [Boolean] true if the bleeding icon is active
def checkbleeding
  XMLData.indicator['IconBLEEDING'] == 'y'
end

# Checks whether the character is grouped.
#
# @return [Boolean] true if the joined icon is active
def checkgrouped
  XMLData.indicator['IconJOINED'] == 'y'
end

# Checks whether the character is dead.
#
# @return [Boolean] true if the dead icon is active
def checkdead
  XMLData.indicator['IconDEAD'] == 'y'
end

# Checks whether the character is bleeding without active stop-bleed spells.
#
# Returns true only if bleeding and neither spell 9909 nor spell 9905 is active.
#
# @return [Boolean] true if actively bleeding without protection
def checkreallybleeding
  checkbleeding and !(Spell[9909].active? or Spell[9905].active?)
end

# Checks whether the character is unable to act: dead, stunned, or webbed.
#
# On GemStone IV, delegates to Status.muckled?. On DragonRealms, checks the
# dead and stunned indicators and webbed status directly.
#
# @return [Boolean] true if muckled, false otherwise
def muckled?
  # need a better DR solution
  if XMLData.game =~ /GS/
    return Status.muckled?
  else
    return checkdead || checkstunned || checkwebbed
  end
end

# Checks whether the character is hidden.
#
# @return [Boolean] true if hidden, false otherwise
def checkhidden
  XMLData.indicator['IconHIDDEN'] == 'y'
end

# Checks whether the character is invisible.
#
# @return [Boolean] true if invisible, false otherwise
def checkinvisible
  XMLData.indicator['IconINVISIBLE'] == 'y'
end

# Checks whether the character is webbed.
#
# @return [Boolean] true if webbed, false otherwise
def checkwebbed
  XMLData.indicator['IconWEBBED'] == 'y'
end

# Checks whether the character is prone.
#
# @return [Boolean] true if prone, false otherwise
def checkprone
  XMLData.indicator['IconPRONE'] == 'y'
end

# Checks whether the character is not standing (sitting, kneeling, prone, etc.).
#
# @return [Boolean] true if not standing, false if standing
def checknotstanding
  XMLData.indicator['IconSTANDING'] == 'n'
end

# Checks whether the character is standing.
#
# @return [Boolean] true if standing, false otherwise
def checkstanding
  XMLData.indicator['IconSTANDING'] == 'y'
end

# Returns the character's name, or checks if it matches one of the given strings.
#
# With no arguments, returns the full character name. With arguments, performs
# a case-insensitive regex match against the character's name.
#
# @param strings [String] names to match against; multiple names are OR'd
# @return [String] the character's name, when no arguments given
# @return [MatchData, nil] the match data if a name matched, nil if no match
# @example Check if character name is Lich
#   checkname("Lich")
# @example Get character name
#   checkname
def checkname(*strings)
  strings.flatten!
  if strings.empty?
    XMLData.name
  else
    XMLData.name =~ /^(?:#{strings.join('|')})/i
  end
end

# Returns an array of nouns for all loot in the room.
#
# @return [Array<String>] item nouns
def checkloot
  GameObj.loot.collect { |item| item.noun }
end

# Toggles whether the calling script receives downstream data from other scripts.
#
# When disabled (I stand alone = true), the script receives only its own output
# and direct script-to-script sends; it ignores the global downstream broadcast.
#
# @return [Boolean] the new state of downstream reception (true = receives, false = standalone)
# @note Requires calling script context; returns nil if called outside a script
def i_stand_alone
  unless (script = Script.current) then echo 'i_stand_alone: cannot identify calling script.'; return nil; end
  script.want_downstream = !script.want_downstream
  return !script.want_downstream
end

# Conditionally logs a message or executes a block when debugging is enabled.
#
# When $LICH_DEBUG is true, executes the block if given, or echoes the arguments.
# When $LICH_DEBUG is false or nil, does nothing.
#
# @param args [Object] objects to echo, if no block is given
# @yieldparam args [Object] arguments passed to the block
# @return [nil] when $LICH_DEBUG is false or nil; block return value or echo return when enabled
# @example Log a debug message
#   debug "Entering combat"  # outputs only if $LICH_DEBUG is true
# @example Execute debug-only code
#   debug { some_expensive_operation }
def debug(*args)
  if $LICH_DEBUG
    if block_given?
      yield(*args)
    else
      echo(*args)
    end
  end
end

# Benchmarks one or more Proc objects by timing 5000 iterations each.
#
# @param contestants [Proc] callable objects to benchmark
# @return [Array<Float>] elapsed times in seconds for each contestant
def timetest(*contestants)
  contestants.collect { |code| start = Time.now; 5000.times { code.call }; Time.now - start }
end

# Converts a decimal integer to a binary string representation.
#
# @param n [Integer] decimal number to convert
# @return [String] binary representation with '0b' prefix, padding removed
def dec2bin(n)
  "0" + [n].pack("N").unpack("B32")[0].sub(/^0+(?=\d)/, '')
end

# Converts a binary string representation to a decimal integer.
#
# @param n [String, Integer] binary string or integer with binary digits
# @return [Integer] decimal value
def bin2dec(n)
  [("0" * 32 + n.to_s)[-32..-1]].pack("B32").unpack("N")[0]
end

# Checks whether the character has been idle for at least the given duration.
#
# Idle time is tracked by $_IDLETIMESTAMP_, which the main loop updates on each
# client input. No action from the script counts as idle; only player input resets
# the timer.
#
# @param time [Numeric] seconds of inactivity to check for; default 60
# @return [Boolean] true if idle for >= time seconds, false otherwise
def idle?(time = 60)
  Time.now - $_IDLETIMESTAMP_ >= time
end

# Sends a command and waits for one of two patterns: success or failure.
#
# Loops resending the command if the game refuses it (roundtime, stun, type-ahead),
# until a line matches one of the success or failure patterns. On success, returns
# the matching line. On failure, returns the matching line or yields it to a block.
# On timeout, returns nil.
#
# Arrays and strings are auto-flattened; patterns are treated as case-insensitive
# regexes.
#
# @param string [String] the command to send
# @param success [String, Array<String>] success patterns; at least one must match
# @param failure [String, Array<String>] failure patterns; a match breaks the loop
# @param timeout [Numeric, nil] seconds to wait before giving up; nil = no timeout
# @yieldparam response [String] the failing response line, before the next resend
# @return [String] the matching line, on success
# @return [nil] on timeout or no game response
# @example
#   selectput("stand", "You stand", "You are already standing")
def selectput(string, success, failure, timeout = nil)
  timeout = timeout.to_f if timeout and !timeout.kind_of?(Numeric)
  success = [success] if success.kind_of? String
  failure = [failure] if failure.kind_of? String
  if !string.kind_of?(String) or !success.kind_of?(Array) or !failure.kind_of?(Array) or timeout && !timeout.kind_of?(Numeric)
    raise ArgumentError, "usage is: selectput(game_command,success_array,failure_array[,timeout_in_secs])"
  end

  success.flatten!
  failure.flatten!
  regex = /#{(success + failure).join('|')}/i
  successre = /#{success.join('|')}/i
  thr = Thread.current

  timethr = Thread.new {
    timeout -= sleep("0.1".to_f) until timeout <= 0
    thr.raise(StandardError)
  } if timeout

  begin
    loop {
      fput(string)
      response = waitforre(regex)
      if successre.match(response.to_s)
        timethr.kill if timethr.alive?
        break(response.string)
      end
      yield(response.string) if block_given?
    }
  rescue
    nil
  end
end

# Toggles whether the calling script receives the global downstream broadcast.
#
# Alias for i_stand_alone; see that method for details.
#
# @return [Boolean] the new state
# @note Requires calling script context; returns nil if called outside a script
def toggle_unique
  unless (script = Script.current) then echo 'toggle_unique: cannot identify calling script.'; return nil; end
  script.want_downstream = !script.want_downstream
end

# Registers one or more scripts to be stopped when the calling script dies.
#
# Script names are added to the calling script's die_with list. When the calling
# script exits, any scripts in this list are killed.
#
# @param vals [String] script names (regex matches supported)
# @return [void]
# @example
#   die_with_me("helper", "monitor")
def die_with_me(*vals)
  unless (script = Script.current) then echo 'die_with_me: cannot identify calling script.'; return nil; end
  script.die_with.push vals
  script.die_with.flatten!
  echo("The following script(s) will now die when I do: #{script.die_with.join(', ')}") unless script.die_with.empty?
end

# Waits for a line matching one of the patterns on the upstream buffer.
#
# The calling script must have requested upstream with toggle_upstream. Blocks
# until a line from the character's input buffer matches one of the patterns
# (case-insensitive regex).
#
# @param strings [String, Regexp] patterns to wait for; multiple patterns are OR'd
# @return [String] the matching line
# @return [false] if the script has not requested the upstream
# @note Returns false without blocking if want_upstream is false, to prevent hangs
def upstream_waitfor(*strings)
  strings.flatten!
  script = Script.current
  unless script.want_upstream then echo("This script wants to listen to the upstream, but it isn't set as receiving the upstream! This will cause a permanent hang, aborting (ask for the upstream with 'toggle_upstream' in the script)"); return false end
  regexpstr = strings.join('|')
  while (line = script.upstream_gets)
    if line =~ /#{regexpstr}/i
      return line
    end
  end
end

# Sends one or more values to another running script's input buffer.
#
# The first value is the target script name (regex prefix match). Subsequent
# values are sent to its downstream buffer if it wants_downstream, otherwise
# to its unique buffer.
#
# @param values [String] target script name and message(s)
# @return [Boolean] true on success, false if script not found
# @example
#   send_to_script("helper", "get sword", "equip sword")
def send_to_script(*values)
  values.flatten!
  if (script = Script.list.find { |val| val.name =~ /^#{values.first}/i })
    if script.want_downstream
      values[1..-1].each { |val| script.downstream_buffer.push(val) }
    else
      values[1..-1].each { |val| script.unique_buffer.push(val) }
    end
    echo("Sent to #{script.name} -- '#{values[1..-1].join(' ; ')}'")
    return true
  else
    echo("'#{values.first}' does not match any active scripts!")
    return false
  end
end

# Sends one or more values to another script's unique (private) buffer.
#
# The first value is the target script name (regex prefix match). Subsequent
# values are sent to its unique buffer, bypassing the global downstream broadcast.
#
# @param values [String] target script name and message(s)
# @return [Boolean] true on success, false if script not found
def unique_send_to_script(*values)
  values.flatten!
  if (script = Script.list.find { |val| val.name =~ /^#{values.first}/i })
    values[1..-1].each { |val| script.unique_buffer.push(val) }
    echo("sent to #{script}: #{values[1..-1].join(' ; ')}")
    return true
  else
    echo("'#{values.first}' does not match any active scripts!")
    return false
  end
end

# Waits for a line matching one of the patterns on the unique (private) buffer.
#
# Blocks until a line in the calling script's unique buffer matches one of the
# patterns (case-insensitive regex). Lines sent via unique_send_to_script arrive
# in this buffer.
#
# @param strings [String, Regexp] patterns to wait for; multiple patterns are OR'd
# @return [String] the matching line
# @note Requires calling script context; returns nil if called outside a script
def unique_waitfor(*strings)
  unless (script = Script.current) then echo 'unique_waitfor: cannot identify calling script.'; return nil; end
  strings.flatten!
  regexp = /#{strings.join('|')}/
  while true
    str = script.unique_gets
    if str =~ regexp
      return str
    end
  end
end

# Retrieves the next line from the calling script's unique (private) buffer.
#
# Blocks until a line is available; non-blocking version is unique_get?.
#
# @return [String] the next line in the unique buffer
# @note Requires calling script context; returns nil if called outside a script
def unique_get
  unless (script = Script.current) then echo 'unique_get: cannot identify calling script.'; return nil; end
  script.unique_gets
end

# Non-blocking retrieval of the next line from the unique buffer, if available.
#
# Returns immediately: a line if one is waiting, nil otherwise.
#
# @return [String, nil] the next line, or nil if buffer is empty
# @note Requires calling script context; returns nil if called outside a script
def unique_get?
  unless (script = Script.current) then echo 'unique_get: cannot identify calling script.'; return nil; end
  script.unique_gets?
end

# Moves through multiple exits in sequence.
#
# Flattens and iterates the direction list, calling move on each. Blocks until
# all moves complete.
#
# @param dirs [String, Array<String>] direction(s) to traverse; accepted values
#   include compass directions (n, s, e, w, ne, nw, se, sw), vertical (up, down),
#   and special (out). See {#move} for details on each direction.
# @return [void]
def multimove(*dirs)
  dirs.flatten.each { |dir| move(dir) }
end

# Returns the direction string 'north'.
#
# @return [String] "north"
def n; 'north'; end

# Returns the direction string 'northeast'.
#
# @return [String] "northeast"
def ne; 'northeast'; end

# Returns the direction string 'east'.
#
# @return [String] "east"
def e; 'east'; end

# Returns the direction string 'southeast'.
#
# @return [String] "southeast"
def se; 'southeast'; end

# Returns the direction string 'south'.
#
# @return [String] "south"
def s; 'south'; end

# Returns the direction string 'southwest'.
#
# @return [String] "southwest"
def sw; 'southwest'; end

# Returns the direction string 'west'.
#
# @return [String] "west"
def w; 'west'; end

# Returns the direction string 'northwest'.
#
# @return [String] "northwest"
def nw; 'northwest'; end

# Returns the direction string 'up'.
#
# @return [String] "up"
def u; 'up'; end

# Returns the direction string 'up'.
#
# @return [String] "up"
def up; 'up'; end

# Returns the direction string 'down'.
#
# @return [String] "down"
def down; 'down'; end

# Returns the direction string 'down'.
#
# @return [String] "down"
def d; 'down'; end

# Returns the direction string 'out'.
#
# @return [String] "out"
def o; 'out'; end

# Returns the direction string 'out'.
#
# @return [String] "out"
def out; 'out'; end

# Moves one exit. Implementation lives in Lich::Common::Move (lib/common/move.rb);
# this shim keeps the top-level name every script calls.
#
# @return [true, false, nil] true moved; false this exit is wrong (callers
#   may drop it from the map); nil blocked for now (keep the exit). After a
#   false or nil, Lich::Common::Move.last_failure names the line and cause.
def move(dir = 'none', giveup_seconds = 10, giveup_lines = 30)
  Lich::Common::Move.move(dir, giveup_seconds, giveup_lines)
end

# Spawns a background thread that waits for health to drop below a threshold.
#
# Launches a thread that blocks until the character's health falls below the
# given value, then executes the provided block or Proc. Useful for triggering
# urgent actions (healing, retreating) when health becomes critical.
#
# @param value [Numeric] the health threshold; triggers when health < value
# @param theproc [Proc, nil] alternative to block; a Proc to execute when triggered
# @yieldreturn [void] the block is called when the condition is met
# @return [Thread] the spawned monitoring thread
# @example
#   watchhealth(50) { fput("cast 1518") }  # heal when health < 50
def watchhealth(value, theproc = nil, &block)
  value = value.to_i
  if block.nil?
    if !theproc.respond_to? :call
      respond "`watchhealth' was not given a block or a proc to execute!"
      return nil
    else
      block = theproc
    end
  end
  Thread.new {
    wait_while { health(value) }
    block.call
  }
end

# Blocks until the given block returns truthy.
#
# @param announce [String, nil] message to respond with if the condition is
#   not already true on entry
# @yieldreturn [Boolean] the condition being waited on
# @return [void]
# @note Blocks the calling thread while it is itself paused (unless exempt
#   via +ignore_pause+), both between polls and after the condition becomes
#   true, before returning control -- so a caller cannot resume past an
#   active pause here.
def wait_until(announce = nil)
  priosave = Thread.current.priority
  Thread.current.priority = 0
  script = Script.current
  unless announce.nil? or yield
    respond(announce)
  end
  loop do
    script&.wait_while_paused!
    if yield
      # The predicate may have blocked or yielded control for a while (e.g.
      # waiting on another thread); re-check pause before honoring its
      # result and returning to the caller, without re-invoking a
      # potentially stateful predicate a second time.
      script&.wait_while_paused!
      break
    end
    sleep 0.25
  end
ensure
  Thread.current.priority = priosave
end

# Blocks while the given block returns truthy.
#
# @param announce [String, nil] message to respond with if the condition is
#   already false on entry
# @yieldreturn [Boolean] the condition being waited on
# @return [void]
# @note Blocks the calling thread while it is itself paused (unless exempt
#   via +ignore_pause+), both between polls and after the condition becomes
#   false, before returning control -- so a caller cannot resume past an
#   active pause here.
def wait_while(announce = nil)
  priosave = Thread.current.priority
  Thread.current.priority = 0
  script = Script.current
  unless announce.nil? or !yield
    respond(announce)
  end
  loop do
    script&.wait_while_paused!
    unless yield
      # See wait_until: re-check pause after the predicate resolves, before
      # returning control, without re-invoking the predicate.
      script&.wait_while_paused!
      break
    end
    sleep 0.25
  end
ensure
  Thread.current.priority = priosave
end

# Returns available room exits, optionally filtered by direction.
#
# @param dir [String] direction to check ("none" returns all exits)
# @return [Array<String>] list of available exit directions; false if no exits
# @example
#   checkpaths #=> ["north", "east", "out"]
# @example
#   checkpaths("north") #=> "north" (truthy) or nil/false
def checkpaths(dir = "none")
  if dir == "none"
    if XMLData.room_exits.empty?
      return false
    else
      return XMLData.room_exits.collect { |room_exits| SHORTDIR[room_exits] }
    end
  else
    XMLData.room_exits.include?(dir) || XMLData.room_exits.include?(SHORTDIR[dir])
  end
end

# Returns the opposite direction.
#
# @param dir [String] a direction (cardinal, intercardinal, or vertical)
# @return [String, Boolean] the reversed direction; false if direction is not recognized
# @example
#   reverse_direction("north") #=> "south"
# @example
#   reverse_direction("northeast") #=> "southwest"
# @note Accepts both long form ("north") and short form ("n"), and their method call equivalents
def reverse_direction(dir)
  if dir == "n" then 's'
  elsif dir == "ne" then 'sw'
  elsif dir == "e" then 'w'
  elsif dir == "se" then 'nw'
  elsif dir == "s" then 'n'
  elsif dir == "sw" then 'ne'
  elsif dir == "w" then 'e'
  elsif dir == "nw" then 'se'
  elsif dir == "up" then 'down'
  elsif dir == "down" then 'up'
  elsif dir == "out" then 'out'
  elsif dir == 'o' then out
  elsif dir == 'u' then 'down'
  elsif dir == 'd' then up
  elsif dir == n then s
  elsif dir == ne then sw
  elsif dir == e then w
  elsif dir == se then nw
  elsif dir == s then n
  elsif dir == sw then ne
  elsif dir == w then e
  elsif dir == nw then se
  elsif dir == u then d
  elsif dir == d then u
  else
    echo("Cannot recognize direction to properly reverse it!"); false
  end
end

# Walks randomly through available exits, optionally repeating until a condition is met.
#
# Without a block, moves one random direction and returns any NPCs in the new room.
# With a block, repeatedly walks until the block returns a truthy value.
# Avoids returning to the previous room by removing the reverse direction from candidates.
#
# @param boundaries [Array<String>] optional room description patterns to match for bouncing back
# @yieldreturn [Boolean] continue walking until truthy
# @return [Array, Boolean, nil] NPCs in room (from checknpcs), block value, or false if no paths
# @example
#   walk #=> ["orc", "warrior"] (NPCs in new room)
# @example
#   walk("forest", "wooded") { checknpcs("orc") }
# @note Updates $last_dir to track the reverse path
def walk(*boundaries, &block)
  boundaries.flatten!
  unless block.nil?
    until (val = yield)
      walk(*boundaries)
    end
    return val
  end
  if $last_dir and !boundaries.empty? and checkroomdescrip =~ /#{boundaries.join('|')}/i
    move($last_dir)
    $last_dir = reverse_direction($last_dir)
    return checknpcs
  end
  dirs = checkpaths
  return checknpcs if dirs.is_a?(FalseClass)
  dirs.delete($last_dir) unless dirs.length < 2
  this_time = rand(dirs.length)
  $last_dir = reverse_direction(dirs[this_time])
  move(dirs[this_time])
  checknpcs
end

# Continuously walks until walk returns falsy.
#
# @return [nil] when walk returns falsy
# @see #walk
def run
  loop { break unless walk }
end

# Returns the character's mind state, or checks it against a value or abbreviation.
#
# No argument returns the text abbreviation (e.g., "clear", "numbed").
# A string is matched case-insensitively against the current state.
# An integer 0-100 checks if mind fill is at or below that percent.
#
# @param string [String, Integer, nil] no arg: returns abbreviation; string: matches state; integer 0-100: compares
# @return [String] abbreviation when no argument
# @return [Boolean] true if the check passes, false otherwise
# @example
#   check_mind #=> "clear"
# @example
#   check_mind("clear") #=> true
# @example
#   check_mind(50) #=> true (if mind is 50% or less)
# @note Deprecated; use checkmind instead
def check_mind(string = nil)
  if string.nil?
    return XMLData.mind_text
  elsif (string.is_a?(String)) and (string.to_i == 0)
    if string =~ /#{XMLData.mind_text}/i
      return true
    else
      return false
    end
  elsif string.to_i.between?(0, 100)
    return string.to_i <= XMLData.mind_value.to_i
  else
    echo("check_mind error! You must provide an integer ranging from 0-100, the common abbreviation of how full your head is, or provide no input to have check_mind return an abbreviation of how filled your head is."); sleep 1
    return false
  end
end

# Returns the character's mind state, or checks it against a level or abbreviation.
#
# No argument returns the text abbreviation (e.g., "clear", "numbed", "saturated").
# A string is matched case-insensitively against the current state.
# An integer 1-8 checks if mind level is at or below that ranking (8 is fully saturated).
#
# @param string [String, Integer, nil] no arg: returns abbreviation; string: matches state; integer 1-8: compares level
# @return [String] abbreviation when no argument
# @return [Boolean] true if the check passes, false otherwise
# @example
#   checkmind #=> "clear"
# @example
#   checkmind("numbed") #=> true
# @example
#   checkmind(3) #=> true (if mind level is 3 or less)
def checkmind(string = nil)
  if string.nil?
    return XMLData.mind_text
  elsif string.is_a?(String) and string.to_i == 0
    if string =~ /#{XMLData.mind_text}/i
      return true
    else
      return false
    end
  elsif string.to_i.between?(1, 8)
    mind_state = ['clear as a bell', 'fresh and clear', 'clear', 'muddled', 'becoming numbed', 'numbed', 'must rest', 'saturated']
    if mind_state.index(XMLData.mind_text)
      mind = mind_state.index(XMLData.mind_text) + 1
      return string.to_i <= mind
    else
      echo "Bad string in checkmind: mind_state"
      nil
    end
  else
    echo("Checkmind error! You must provide an integer ranging from 1-8 (7 is fried, 8 is 100% fried), the common abbreviation of how full your head is, or provide no input to have checkmind return an abbreviation of how filled your head is."); sleep 1
    return false
  end
end

# Returns the character's mind fill percentage, or checks it against a threshold.
#
# @param num [Integer, nil] no argument returns current percent; integer compares
# @return [Integer] the mind fill percentage (0-100) when no argument
# @return [Boolean] true if mind percent is at or above the threshold
# @example
#   percentmind #=> 45
# @example
#   percentmind(50) #=> false (if mind is 45%)
def percentmind(num = nil)
  if num.nil?
    XMLData.mind_value
  else
    XMLData.mind_value >= num.to_i
  end
end

# Checks if the character's mind is fried ("must rest" or "saturated").
#
# @return [Boolean] true if mind state indicates being fried
# @example
#   checkfried #=> true
def checkfried
  if XMLData.mind_text =~ /must rest|saturated/
    true
  else
    false
  end
end

# Checks if the character's mind is at saturation (100% full, completely fried).
#
# @return [Boolean] true if mind state is "saturated"
# @example
#   checksaturated #=> true
def checksaturated
  if XMLData.mind_text =~ /saturated/
    true
  else
    false
  end
end

# Returns the character's current mana, or checks it against a threshold.
#
# @deprecated Use {Char.mana} or {Char.mana?} instead
# @param num [Integer, nil] no argument returns current mana; integer compares
# @return [Integer] current mana when no argument
# @return [Boolean] true if mana is at or above the threshold
# @example
#   checkmana #=> 150
# @example
#   checkmana(100) #=> true
def checkmana(num = nil)
  Lich.deprecated('checkmana', 'Char.mana', caller[0])
  if num.nil?
    XMLData.mana
  else
    XMLData.mana >= num.to_i
  end
end

# Returns the character's maximum mana.
#
# @deprecated Use {Char.maxmana} instead
# @return [Integer] maximum mana
# @example
#   maxmana #=> 200
def maxmana
  Lich.deprecated('maxmana', 'Char.maxmana', caller[0])
  XMLData.max_mana
end

# Returns the character's mana as a percentage of maximum, or checks it against a threshold.
#
# @deprecated Use {Char.percent_mana} instead
# @param num [Integer, nil] no argument returns current percent; integer compares
# @return [Integer] mana percentage (0-100) when no argument; defaults to 100 if max mana is 0
# @return [Boolean] true if mana percent is at or above the threshold
# @example
#   percentmana #=> 75
# @example
#   percentmana(50) #=> true
def percentmana(num = nil)
  Lich.deprecated('percentmana', 'Char.percent_mana', caller[0])
  if XMLData.max_mana == 0
    percent = 100
  else
    percent = ((XMLData.mana.to_f / XMLData.max_mana.to_f) * 100).to_i
  end
  if num.nil?
    percent
  else
    percent >= num.to_i
  end
end

# Returns the character's current health, or checks it against a threshold.
#
# @deprecated Use {Char.health} or {Char.health?} instead
# @param num [Integer, nil] no argument returns current health; integer compares
# @return [Integer] current health when no argument
# @return [Boolean] true if health is at or above the threshold
# @example
#   checkhealth #=> 85
# @example
#   checkhealth(50) #=> true
def checkhealth(num = nil)
  Lich.deprecated('checkhealth', 'Char.health', caller[0])
  if num.nil?
    XMLData.health
  else
    XMLData.health >= num.to_i
  end
end

# Returns the character's maximum health.
#
# @deprecated Use {Char.max_health} instead
# @return [Integer] maximum health
# @example
#   maxhealth #=> 100
def maxhealth
  Lich.deprecated('maxhealth', 'Char.max_health', caller[0])
  XMLData.max_health
end

# Returns the character's health as a percentage of maximum, or checks it against a threshold.
#
# @deprecated Use {Char.percent_health} instead
# @param num [Integer, nil] no argument returns current percent; integer compares
# @return [Integer] health percentage (0-100) when no argument
# @return [Boolean] true if health percent is at or above the threshold
# @example
#   percenthealth #=> 85
# @example
#   percenthealth(50) #=> true
def percenthealth(num = nil)
  Lich.deprecated('percenthealth', 'Char.percent_health', caller[0])
  if num.nil?
    ((XMLData.health.to_f / XMLData.max_health.to_f) * 100).to_i
  else
    ((XMLData.health.to_f / XMLData.max_health.to_f) * 100).to_i >= num.to_i
  end
end

# Returns the character's current spirit, or checks it against a threshold.
#
# @deprecated Use {Char.spirit} or {Char.spirit?} instead
# @param num [Integer, nil] no argument returns current spirit; integer compares
# @return [Integer] current spirit when no argument
# @return [Boolean] true if spirit is at or above the threshold
# @example
#   checkspirit #=> 60
# @example
#   checkspirit(50) #=> true
def checkspirit(num = nil)
  Lich.deprecated('checkspirit', 'Char.spirit', caller[0])
  if num.nil?
    XMLData.spirit
  else
    XMLData.spirit >= num.to_i
  end
end

# Returns the character's maximum spirit.
#
# @deprecated Use {Char.max_spirit} instead
# @return [Integer] maximum spirit
# @example
#   maxspirit #=> 80
def maxspirit
  Lich.deprecated('maxspirit', 'Char.max_spirit', caller[0])
  XMLData.max_spirit
end

# Returns the character's spirit as a percentage of maximum, or checks it against a threshold.
#
# @deprecated Use {Char.percent_spirit} instead
# @param num [Integer, nil] no argument returns current percent; integer compares
# @return [Integer] spirit percentage (0-100) when no argument
# @return [Boolean] true if spirit percent is at or above the threshold
# @example
#   percentspirit #=> 75
# @example
#   percentspirit(50) #=> true
def percentspirit(num = nil)
  Lich.deprecated('percentspirit', 'Char.percent_spirit', caller[0])
  if num.nil?
    ((XMLData.spirit.to_f / XMLData.max_spirit.to_f) * 100).to_i
  else
    ((XMLData.spirit.to_f / XMLData.max_spirit.to_f) * 100).to_i >= num.to_i
  end
end

# Returns the character's current stamina, or checks it against a threshold.
#
# @deprecated Use {Char.stamina} or {Char.stamina?} instead
# @param num [Integer, nil] no argument returns current stamina; integer compares
# @return [Integer] current stamina when no argument
# @return [Boolean] true if stamina is at or above the threshold
# @example
#   checkstamina #=> 90
# @example
#   checkstamina(50) #=> true
def checkstamina(num = nil)
  Lich.deprecated('checkstamina', 'Char.stamina', caller[0])
  if num.nil?
    XMLData.stamina
  else
    XMLData.stamina >= num.to_i
  end
end

# Returns the character's maximum stamina.
#
# @deprecated Use {Char.max_stamina} instead
# @return [Integer] maximum stamina
# @example
#   maxstamina #=> 100
def maxstamina()
  Lich.deprecated('maxstamina', 'Char.max_stamina', caller[0])
  XMLData.max_stamina
end

# Returns the character's stamina as a percentage of maximum, or checks it against a threshold.
#
# @deprecated Use {Char.percent_stamina} instead
# @param num [Integer, nil] no argument returns current percent; integer compares
# @return [Integer] stamina percentage (0-100) when no argument; defaults to 100 if max stamina is 0
# @return [Boolean] true if stamina percent is at or above the threshold
# @example
#   percentstamina #=> 90
# @example
#   percentstamina(50) #=> true
def percentstamina(num = nil)
  Lich.deprecated('percentstamina', 'Char.percent_stamina', caller[0])
  if XMLData.max_stamina == 0
    percent = 100
  else
    percent = ((XMLData.stamina.to_f / XMLData.max_stamina.to_f) * 100).to_i
  end
  if num.nil?
    percent
  else
    percent >= num.to_i
  end
end

# Returns the character's maximum concentration.
#
# @return [Integer] maximum concentration
# @example
#   maxconcentration #=> 50
def maxconcentration()
  XMLData.max_concentration
end

# Returns the character's concentration as a percentage of maximum, or checks it against a threshold.
#
# @param num [Integer, nil] no argument returns current percent; integer compares
# @return [Integer] concentration percentage (0-100) when no argument; defaults to 100 if max concentration is 0
# @return [Boolean] true if concentration percent is at or above the threshold
# @example
#   percentconcentration #=> 60
# @example
#   percentconcentration(50) #=> true
def percentconcentration(num = nil)
  if XMLData.max_concentration == 0
    percent = 100
  else
    percent = ((XMLData.concentration.to_f / XMLData.max_concentration.to_f) * 100).to_i
  end
  if num.nil?
    percent
  else
    percent >= num.to_i
  end
end

# Returns the character's stance, or checks it against a stance name or value.
#
# No argument returns the stance abbreviation (e.g., "Off", "Forward", "Neutral").
# A string is matched against stance abbreviations: off/adv/for/neu/gua/def.
# An integer 0-100 checks for an exact stance value match.
#
# @deprecated Use {Char.stance} instead
# @param num [String, Integer, nil] no arg: returns abbreviation; string: off/adv/for/neu/gua/def; integer: exact value
# @return [String] stance abbreviation when no argument
# @return [Boolean] true if the check passes, false on invalid argument
# @example
#   checkstance #=> "Neutral"
# @example
#   checkstance("forward") #=> true
# @example
#   checkstance(50) #=> true (if stance value is exactly 50)
def checkstance(num = nil)
  Lich.deprecated('checkstance', 'Char.stance', caller[0])
  if num.nil?
    XMLData.stance_text
  elsif (num.is_a?(String)) and (num.to_i == 0)
    if num =~ /off/i
      XMLData.stance_value == 0
    elsif num =~ /adv/i
      XMLData.stance_value.between?(01, 20)
    elsif num =~ /for/i
      XMLData.stance_value.between?(21, 40)
    elsif num =~ /neu/i
      XMLData.stance_value.between?(41, 60)
    elsif num =~ /gua/i
      XMLData.stance_value.between?(61, 80)
    elsif num =~ /def/i
      XMLData.stance_value == 100
    else
      echo "checkstance: invalid argument (#{num}).  Must be off/adv/for/neu/gua/def or 0-100"
      nil
    end
  elsif (num.is_a?(Integer)) or (num =~ /^[0-9]+$/ and (num = num.to_i))
    XMLData.stance_value == num.to_i
  else
    echo "checkstance: invalid argument (#{num}).  Must be off/adv/for/neu/gua/def or 0-100"
    nil
  end
end

# Returns the character's stance as a numeric value, or checks it against a threshold.
#
# @deprecated Use {Char.percent_stance} instead
# @param num [Integer, nil] no argument returns current stance value; integer compares
# @return [Integer] stance value (0-100) when no argument
# @return [Boolean] true if stance value is at or above the threshold
# @example
#   percentstance #=> 50
# @example
#   percentstance(40) #=> true
def percentstance(num = nil)
  Lich.deprecated('percentstance', 'Char.percent_stance', caller[0])
  if num.nil?
    XMLData.stance_value
  else
    XMLData.stance_value >= num.to_i
  end
end

# Returns the character's encumbrance state, or checks it against a level or name.
#
# No argument returns the encumbrance text (e.g., "lightly encumbered").
# An integer compares: true if the given value is at or below current encumbrance.
# A string is matched case-insensitively against the current state name.
#
# @deprecated Use {Char.encumbrance} instead
# @param string [String, Integer, nil] no arg: returns text; integer: compares level; string: matches state name
# @return [String] encumbrance text when no argument
# @return [Boolean] true if the check passes, false otherwise
# @example
#   checkencumbrance #=> "lightly encumbered"
# @example
#   checkencumbrance(2) #=> true (if encumbrance is 2 or higher)
# @example
#   checkencumbrance("lightly") #=> true
def checkencumbrance(string = nil)
  Lich.deprecated('checkencumbrance', 'Char.encumbrance', caller[0])
  if string.nil?
    XMLData.encumbrance_text
  elsif (string.is_a?(Integer)) or (string =~ /^[0-9]+$/ and (string = string.to_i))
    string <= XMLData.encumbrance_value
  else
    # fixme
    if string =~ /#{XMLData.encumbrance_text}/i
      true
    else
      false
    end
  end
end

# Returns the character's encumbrance as a numeric level, or checks it against a threshold.
#
# @deprecated Use {Char.percent_encumbrance} instead
# @param num [Integer, nil] no argument returns current encumbrance level; integer compares
# @return [Integer] encumbrance level when no argument
# @return [Boolean] true if the given value is at or below current encumbrance
# @example
#   percentencumbrance #=> 3
# @example
#   percentencumbrance(2) #=> false (if encumbrance is 3)
def percentencumbrance(num = nil)
  Lich.deprecated('percentencumbrance', 'Char.percent_encumbrance', caller[0])
  if num.nil?
    XMLData.encumbrance_value
  else
    num.to_i <= XMLData.encumbrance_value
  end
end

# Returns the current area name, or checks it against one or more patterns.
#
# Area is extracted from the room title (before the first comma).
# No arguments returns the current area name.
# Multiple patterns are joined with | and matched case-insensitively.
#
# @param strings [Array<String>] optional patterns to match
# @return [String] area name when no arguments
# @return [Boolean, nil] match result when patterns are given
# @example
#   checkarea #=> "Icemule Trace"
# @example
#   checkarea("Icemule", "Leth") #=> true or nil
def checkarea(*strings)
  strings.flatten!
  if strings.empty?
    XMLData.room_title.split(',').first.delete_prefix('[')
  else
    XMLData.room_title.split(',').first =~ /#{strings.join('|')}/i
  end
end

# Returns the current room title, or checks it against one or more patterns.
#
# No arguments returns the full room title.
# Multiple patterns are joined with | and matched case-insensitively.
#
# @param strings [Array<String>] optional patterns to match
# @return [String] room title when no arguments
# @return [Boolean, nil] match result when patterns are given
# @example
#   checkroom #=> "[Icemule Trace, Town Square]"
# @example
#   checkroom("Town Square", "Market") #=> true or nil
def checkroom(*strings)
  strings.flatten!
  if strings.empty?
    XMLData.room_title.chomp
  else
    XMLData.room_title =~ /#{strings.join('|')}/i
  end
end

# Checks if the character is outside (room has obvious paths).
#
# @return [Boolean] true if the room exits string contains "Obvious paths:"
# @example
#   outside? #=> true
def outside?
  if XMLData.room_exits_string =~ /Obvious paths:/
    true
  else
    false
  end
end

# Returns the familiar's area name, or checks it against one or more patterns.
#
# Area is extracted from the familiar's room title (before the first comma).
# No arguments returns the current familiar area name.
# Multiple patterns are joined with | and matched case-insensitively.
#
# @param strings [Array<String>] optional patterns to match
# @return [String] familiar's area name when no arguments
# @return [Boolean, nil] match result when patterns are given
# @example
#   checkfamarea #=> "Icemule Trace"
# @example
#   checkfamarea("Icemule") #=> true or nil
def checkfamarea(*strings)
  strings.flatten!
  if strings.empty? then return XMLData.familiar_room_title.split(',').first.delete_prefix('[') end

  XMLData.familiar_room_title.split(',').first =~ /#{strings.join('|')}/i
end

# Returns available exits in the familiar's room, optionally filtered by direction.
#
# @param dir [String] direction to check ("none" returns all exits)
# @return [Array<String>] list of available exit directions; false if no exits
# @example
#   checkfampaths #=> ["north", "east"]
# @example
#   checkfampaths("north") #=> true or false
def checkfampaths(dir = "none")
  if dir == "none"
    if XMLData.familiar_room_exits.empty?
      return false
    else
      return XMLData.familiar_room_exits
    end
  else
    XMLData.familiar_room_exits.include?(dir)
  end
end

# Returns the familiar's room title, or checks it against one or more patterns.
#
# No arguments returns the full familiar room title.
# Multiple patterns are joined with | and matched case-insensitively.
#
# @param strings [Array<String>] optional patterns to match
# @return [String] familiar's room title when no arguments
# @return [Boolean, nil] match result when patterns are given
# @example
#   checkfamroom #=> "[Icemule Trace, Town Square]"
# @example
#   checkfamroom("Town Square") #=> true or nil
def checkfamroom(*strings)
  strings.flatten!; if strings.empty? then return XMLData.familiar_room_title.chomp end

  XMLData.familiar_room_title =~ /#{strings.join('|')}/i
end

# Returns the NPCs in the familiar's room, or checks for matching NPC names.
#
# Returns false if the familiar's room has no NPCs and no patterns are given.
# NPC names are extracted from the full NPC list (last word of each entry).
# Multiple patterns are joined with | and matched case-insensitively.
#
# @param strings [Array<String>] optional NPC name patterns to find
# @return [Array<String>] NPC names when no arguments
# @return [String, Boolean] first matching NPC name, or false if none match
# @example
#   checkfamnpcs #=> ["clerk", "guard"]
# @example
#   checkfamnpcs("clerk") #=> "clerk"
# @example
#   checkfamnpcs("dragon") #=> false
def checkfamnpcs(*strings)
  parsed = Array.new
  XMLData.familiar_npcs.each { |val| parsed.push(val.split.last) }
  if strings.empty?
    if parsed.empty?
      return false
    else
      return parsed
    end
  else
    if (mtch = strings.find { |lookfor| parsed.find { |critter| critter =~ /#{lookfor}/ } })
      return mtch
    else
      return false
    end
  end
end

# Returns the player characters in the familiar's room, or checks for matches.
#
# Returns false if the familiar's room has no PCs and no patterns are given.
# PC names are extracted by removing titles and parsing the first proper noun.
# Multiple patterns are joined with \| and matched case-insensitively with word boundaries.
#
# @param strings [Array<String>] optional PC name patterns to find
# @return [Array<String>] PC names when no arguments
# @return [Array<String>] all matching PC names
# @return [Boolean] false if no PCs or no matches
# @example
#   checkfampcs #=> ["Vawn", "Strata"]
# @example
#   checkfampcs("Vawn") #=> ["Vawn"]
# @example
#   checkfampcs("Nobody") #=> false
def checkfampcs(*strings)
  familiar_pcs = Array.new
  XMLData.familiar_pcs.to_s.gsub(/Lord |Lady |Great |High |Renowned |Grand |Apprentice |Novice |Journeyman /, '').split(',').each { |line| familiar_pcs.push(line.slice(/[A-Z][a-z]+/)) }
  if familiar_pcs.empty?
    return false
  elsif strings.empty?
    return familiar_pcs
  else
    regexpstr = strings.join('|\b')
    peeps = familiar_pcs.find_all { |val| val =~ /\b#{regexpstr}/i }
    if peeps.empty?
      return false
    else
      return peeps
    end
  end
end

# Returns the player characters in the current room, or checks for matches.
#
# Returns nil if the room has no PCs and no patterns are given.
# Returns false if no PCs or no matches when patterns are given.
# PC names are extracted from GameObj.pcs collection.
# Pattern is built from all given strings joined with space and matched with word boundary.
#
# @param strings [Array<String>] optional PC name patterns to find
# @return [Array<String>] PC nouns when no arguments
# @return [String] first matching PC noun
# @return [nil, Boolean] nil if no PCs and no args; false if patterns given but no matches
# @example
#   checkpcs #=> ["Vawn", "Strata"]
# @example
#   checkpcs("Vawn") #=> "Vawn"
# @example
#   checkpcs("Nobody") #=> false
def checkpcs(*strings)
  pcs = GameObj.pcs.collect { |pc| pc.noun }
  if pcs.empty?
    if strings.empty? then return nil else return false end
  end
  strings.flatten!
  if strings.empty?
    pcs
  else
    regexpstr = strings.join(' ')
    pcs.find { |pc| regexpstr =~ /\b#{pc}/i }
  end
end

# Returns the NPCs in the current room, or checks for matching NPC names.
#
# Returns nil if the room has no NPCs and no patterns are given.
# Returns false if no NPCs or no matches when patterns are given.
# NPC names are extracted from GameObj.npcs collection.
# Pattern is built from all given strings joined with space and matched with word boundary.
#
# @param strings [Array<String>] optional NPC name patterns to find
# @return [Array<String>] NPC nouns when no arguments
# @return [String] first matching NPC noun
# @return [nil, Boolean] nil if no NPCs and no args; false if patterns given but no matches
# @example
#   checknpcs #=> ["orc", "warrior"]
# @example
#   checknpcs("orc") #=> "orc"
# @example
#   checknpcs("dragon") #=> false
def checknpcs(*strings)
  npcs = GameObj.npcs.collect { |npc| npc.noun }
  if npcs.empty?
    if strings.empty? then return nil else return false end
  end
  strings.flatten!
  if strings.empty?
    npcs
  else
    regexpstr = strings.join(' ')
    npcs.find { |npc| regexpstr =~ /\b#{npc}/i }
  end
end

# Returns the count of NPCs in the current room.
#
# @return [Integer] number of NPCs
# @example
#   count_npcs #=> 3
def count_npcs
  checknpcs.length
end

# Returns the item in the character's right hand, or checks if it matches a pattern.
#
# Returns nil if the right hand is empty or cannot be identified.
# No arguments returns the item noun.
# Multiple patterns are joined with | and matched case-insensitively.
#
# @param hand [Array<String>] optional item name patterns to match
# @return [String] item noun when no arguments
# @return [String, nil] matching pattern or nil if hand is empty or patterns do not match
# @example
#   checkright #=> "sword"
# @example
#   checkright("sword", "axe") #=> "sword"
# @example
#   checkright("shield") #=> nil
def checkright(*hand)
  if GameObj.right_hand.nil? then return nil end

  hand.flatten!
  if GameObj.right_hand.name == "Empty" or GameObj.right_hand.name.empty?
    nil
  elsif hand.empty?
    GameObj.right_hand.noun
  else
    hand.find { |instance| GameObj.right_hand.name =~ /#{instance}/i }
  end
end

# Returns the item in the character's left hand, or checks if it matches a pattern.
#
# Returns nil if the left hand is empty or cannot be identified.
# No arguments returns the item noun.
# Multiple patterns are joined with | and matched case-insensitively.
#
# @param hand [Array<String>] optional item name patterns to match
# @return [String] item noun when no arguments
# @return [String, nil] matching pattern or nil if hand is empty or patterns do not match
# @example
#   checkleft #=> "shield"
# @example
#   checkleft("shield", "staff") #=> "shield"
# @example
#   checkleft("sword") #=> nil
def checkleft(*hand)
  if GameObj.left_hand.nil? then return nil end

  hand.flatten!
  if GameObj.left_hand.name == "Empty" or GameObj.left_hand.name.empty?
    nil
  elsif hand.empty?
    GameObj.left_hand.noun
  else
    hand.find { |instance| GameObj.left_hand.name =~ /#{instance}/i }
  end
end

# Returns the current room description, or checks if it matches a pattern.
#
# @param val [Array<String>] optional patterns to match against the description
# @return [String] the room description when no arguments are given
# @return [MatchData, nil] the match result if the description matches the given patterns, nil otherwise
# @example Get the full room description
#   checkroomdescrip
# @example Check if the description contains a keyword
#   checkroomdescrip('archway')
def checkroomdescrip(*val)
  val.flatten!
  if val.empty?
    return XMLData.room_description
  else
    return XMLData.room_description =~ /#{val.join('|')}/i
  end
end

# Returns the familiar's current room description, or checks if it matches a pattern.
#
# @param val [Array<String>] optional patterns to match against the description
# @return [String] the familiar's room description when no arguments are given
# @return [MatchData, nil] the match result if the description matches the given patterns, nil otherwise
# @example Get the familiar's room description
#   checkfamroomdescrip
# @example Check the familiar's location
#   checkfamroomdescrip('forest')
def checkfamroomdescrip(*val)
  val.flatten!
  if val.empty?
    return XMLData.familiar_room_description
  else
    return XMLData.familiar_room_description =~ /#{val.join('|')}/i
  end
end

# Checks whether all given spells are currently active.
#
# Returns false immediately if any spell is not active, or if no spells are active at all.
#
# @param spells [Array<String, Integer>] spell names or IDs to check
# @return [Boolean] true if all spells are active; false if any are inactive or none are active
# @example Check if a single spell is active
#   checkspell('Defensive Strength')
# @example Check if multiple spells are all active
#   checkspell('Strength', 'Regeneration') #=> true only if both are active
def checkspell(*spells)
  spells.flatten!
  return false if Spell.active.empty?

  spells.each { |spell| return false unless Spell[spell].active? }
  true
end

# Returns the currently prepared spell, or checks if a spell is prepared.
#
# @param spell [String, nil] optional spell name to check; name is matched from the start
# @return [String] the prepared spell abbreviation when no argument is given
# @return [MatchData, nil] the match result if the spell name matches the prepared spell, nil otherwise
# @example Get the prepared spell
#   checkprep #=> "CS"
# @example Check if a specific spell is prepared
#   checkprep('Cure') #=> MatchData or nil
def checkprep(spell = nil)
  if spell.nil?
    XMLData.prepared_spell
  elsif !spell.is_a?(String)
    echo("Checkprep error, spell # not implemented!  You must use the spell name")
    false
  else
    XMLData.prepared_spell =~ /^#{spell}/i
  end
end

# Gets or sets the script thread's priority relative to other threads.
#
# The priority cap is 3; higher values request execution before the send/recv threads and are ignored.
#
# @param val [Integer, nil] optional priority level to set; capped at 3
# @return [Integer] the current thread priority after getting or setting
# @note Setting priority above 3 is rejected with an echo; the existing priority is unchanged
# @example Get the current priority
#   setpriority #=> 0
# @example Set priority to 2
#   setpriority(2)
def setpriority(val = nil)
  if val.nil? then return Thread.current.priority end

  if val.to_i > 3
    echo("You're trying to set a script's priority as being higher than the send/recv threads (this is telling Lich to run the script before it even gets data to give the script, and is useless); the limit is 3")
    return Thread.current.priority
  else
    Thread.current.group.list.each { |thr| thr.priority = val.to_i }
    return Thread.current.priority
  end
end

# Returns the character's active bounty task, if any.
#
# @return [String] the bounty task name or description
# @return [nil] when no bounty task is active
# @example
#   checkbounty #=> "Find the kidnapped maiden" or nil
def checkbounty
  if XMLData.bounty_task
    return XMLData.bounty_task
  else
    return nil
  end
end

# Checks whether the character is asleep (GemStone IV only).
#
# @return [Boolean] true if asleep; false otherwise
# @return [void] raises an error in DragonRealms
# @raise [RuntimeError] in games other than GemStone IV
# @example
#   checksleeping #=> true or false in GemStone IV
def checksleeping
  return Status.sleeping? if XMLData.game =~ /GS/
  fail "Error: toplevel checksleeping command not enabled in #{XMLData.game}"
end

# Checks whether the character is asleep (GemStone IV only).
#
# Alias for {#checksleeping}.
#
# @return [Boolean] true if asleep; false otherwise
# @raise [RuntimeError] in games other than GemStone IV
# @example
#   sleeping? #=> true or false in GemStone IV
def sleeping?
  return Status.sleeping? if XMLData.game =~ /GS/
  fail "Error: toplevel sleeping? command not enabled in #{XMLData.game}"
end

# Checks whether the character is bound (GemStone IV only).
#
# @return [Boolean] true if bound; false otherwise
# @raise [RuntimeError] in games other than GemStone IV
# @example
#   checkbound #=> true or false in GemStone IV
def checkbound
  return Status.bound? if XMLData.game =~ /GS/
  fail "Error: toplevel checkbound command not enabled in #{XMLData.game}"
end

# Checks whether the character is bound (GemStone IV only).
#
# Alias for {#checkbound}.
#
# @return [Boolean] true if bound; false otherwise
# @raise [RuntimeError] in games other than GemStone IV
# @example
#   bound? #=> true or false in GemStone IV
def bound?
  return Status.bound? if XMLData.game =~ /GS/
  fail "Error: toplevel bound? command not enabled in #{XMLData.game}"
end

# Checks whether the character is silenced (GemStone IV only).
#
# @return [Boolean] true if silenced; false otherwise
# @raise [RuntimeError] in games other than GemStone IV
# @example
#   checksilenced #=> true or false in GemStone IV
def checksilenced
  return Status.silenced? if XMLData.game =~ /GS/
  fail "Error: toplevel checksilenced command not enabled in #{XMLData.game}"
end

# Checks whether the character is silenced (GemStone IV only).
#
# Alias for {#checksilenced}.
#
# @return [Boolean] true if silenced; false otherwise
# @raise [RuntimeError] in games other than GemStone IV
# @example
#   silenced? #=> true or false in GemStone IV
def silenced?
  return Status.silenced? if XMLData.game =~ /GS/
  fail "Error: toplevel silenced command not enabled in #{XMLData.game}"
end

# Checks whether the character is calmed (GemStone IV only).
#
# @return [Boolean] true if calmed; false otherwise
# @raise [RuntimeError] in games other than GemStone IV
# @example
#   checkcalmed #=> true or false in GemStone IV
def checkcalmed
  return Status.calmed? if XMLData.game =~ /GS/
  fail "Error: toplevel checkcalmed command not enabled in #{XMLData.game}"
end

# Checks whether the character is calmed (GemStone IV only).
#
# Alias for {#checkcalmed}.
#
# @return [Boolean] true if calmed; false otherwise
# @raise [RuntimeError] in games other than GemStone IV
# @example
#   calmed? #=> true or false in GemStone IV
def calmed?
  return Status.calmed? if XMLData.game =~ /GS/
  fail "Error: toplevel calmed? command not enabled in #{XMLData.game}"
end

# Checks whether the character is marked for cutthroat PvP (GemStone IV only).
#
# @return [Boolean] true if cutthroat is active; false otherwise
# @raise [RuntimeError] in games other than GemStone IV
# @example
#   checkcutthroat #=> true or false in GemStone IV
def checkcutthroat
  return Status.cutthroat? if XMLData.game =~ /GS/
  fail "Error: toplevel checkcutthroat command not enabled in #{XMLData.game}"
end

# Checks whether the character is marked for cutthroat PvP (GemStone IV only).
#
# Alias for {#checkcutthroat}.
#
# @return [Boolean] true if cutthroat is active; false otherwise
# @raise [RuntimeError] in games other than GemStone IV
# @example
#   cutthroat? #=> true or false in GemStone IV
def cutthroat?
  return Status.cutthroat? if XMLData.game =~ /GS/
  fail "Error: toplevel cutthroat? command not enabled in #{XMLData.game}"
end

# Returns the calling script's variable store.
#
# @return [Hash] the script's vars hash, used to persist data across game resets
# @return [nil] if the calling script cannot be identified
# @example Store and retrieve a script variable
#   variable["last_spell"] = "Strength"
#   variable["last_spell"] #=> "Strength"
def variable
  unless (script = Script.current) then echo 'variable: cannot identify calling script.'; return nil; end
  script.vars
end

# Pauses script execution for the specified duration.
#
# Accepts numeric seconds or a string with a suffix: 'm' for minutes, 'h' for hours, 'd' for days.
#
# @param num [Numeric, String] the duration to pause; default 1 second
# @return [void]
# @example Pause for 5 seconds
#   pause(5)
# @example Pause for 2 minutes
#   pause('2m')
# @example Pause for 1 hour
#   pause('1h')
def pause(num = 1)
  if num.to_s =~ /m/
    Script.execution_sleep((num.sub(/m/, '').to_f * 60))
  elsif num.to_s =~ /h/
    Script.execution_sleep((num.sub(/h/, '').to_f * 3600))
  elsif num.to_s =~ /d/
    Script.execution_sleep((num.sub(/d/, '').to_f * 86400))
  else
    Script.execution_sleep(num.to_f)
  end
end

# Casts a spell by name, ID, or Spell object.
#
# Delegates to the Spell object's cast method with optional target and result tracking.
#
# @param spell [String, Integer, Spell] the spell name, ID, or Spell object to cast
# @param target [String, nil] optional target for the spell
# @param results_of_interest [Array, nil] optional spell results to track
# @return [Boolean] true if the spell cast successfully; false if the spell could not be found or cast
# @example Cast a spell by name
#   cast('Strength')
# @example Cast a spell by ID with a target
#   cast(101, 'Pibald')
def cast(spell, target = nil, results_of_interest = nil)
  if spell.is_a?(Spell)
    spell.cast(target, results_of_interest)
  elsif ((spell.is_a?(Integer)) or (spell.to_s =~ /^[0-9]+$/)) and (find_spell = Spell[spell.to_i])
    find_spell.cast(target, results_of_interest)
  elsif (spell.is_a?(String)) and (find_spell = Spell[spell])
    find_spell.cast(target, results_of_interest)
  else
    echo "cast: invalid spell (#{spell})"
    false
  end
end

# Clears the calling script's downstream buffer.
#
# @param _opt [Integer] unused; retained for compatibility
# @return [Boolean] false if the calling script cannot be identified; true otherwise
# @example
#   clear #=> true
def clear(_opt = 0)
  unless (script = Script.current) then respond('--- clear: Unable to identify calling script.'); return false; end
  script.clear
end

# Waits for a game line matching a string pattern and jumps to a label on match.
#
# When given two arguments, registers the label and pattern for later use by {#matchwait};
# the actual wait and jump occur in matchwait. When given more arguments, loops until a game
# line matches one of the patterns, returning the matched line.
#
# @param label [String] label to jump to on match; converted to string
# @param string [String, Regexp] pattern or regex to match
# @return [String] the matched game line when enough arguments are given to wait immediately
# @return [nil] when match is called with two arguments to queue for matchwait
# @raise [SystemExit] when jumping to a label via {#goto}
# @example Register a label and pattern for later
#   match :get_success, "You get"
# @example Wait immediately for the first of multiple patterns
#   match :get_success, "You get", :get_fail, "What were you"
def match(label, string)
  strings = [label, string]
  strings.flatten!
  unless (script = Script.current) then echo("An unknown script thread tried to fetch a game line from the queue, but Lich can't process the call without knowing which script is calling! Aborting..."); Thread.current.kill; return false end
  if strings.empty? then echo("Error! 'match' was given no strings to look for!"); sleep 1; return false end
  unless strings.length == 2
    while (line_in = script.gets)
      strings.each { |string|
        if line_in =~ /#{string}/ then return $~.to_s end
      }
    end
  else
    if script.respond_to?(:match_stack_add)
      script.match_stack_add(strings.first.to_s, strings.last)
    else
      script.match_stack_labels.push(strings[0].to_s)
      script.match_stack_strings.push(strings[1])
    end
  end
end

# Waits for a game line matching one of several patterns, with a time limit.
#
# Returns false immediately if the timeout expires or if any pattern argument is not a string or regexp.
#
# @param secs [Numeric] seconds to wait before timing out
# @param strings [Array<String, Regexp>] patterns to match against game lines
# @return [String] the matched game line
# @return [false] if the timeout is exceeded or if secs is not numeric
# @example Wait up to 10 seconds for one of two responses
#   matchtimeout(10, "You get", "What were you")
def matchtimeout(secs, *strings)
  unless (Script.current) then echo("An unknown script thread tried to fetch a game line from the queue, but Lich can't process the call without knowing which script is calling! Aborting..."); Thread.current.kill; return false end
  unless (secs.is_a?(Float) || secs.is_a?(Integer))
    echo('matchtimeout error! You appear to have given it a string, not a #! Syntax:  matchtimeout(30, "You stand up")')
    return false
  end
  strings.flatten!
  if strings.empty?
    echo("matchtimeout without any strings to wait for!")
    sleep 1
    return false
  end
  regexpstr = strings.join('|')
  end_time = Time.now.to_f + secs
  loop {
    line = get?
    if line.nil?
      sleep 0.1
    elsif line =~ /#{regexpstr}/i
      return line
    end
    if (Time.now.to_f > end_time)
      return false
    end
  }
end

# Waits for a game line matching a pattern and returns the text before the match.
#
# @param strings [Array<String, Regexp>] patterns to match
# @return [String] the text before the first match (via Ruby's $` special variable)
# @example
#   matchbefore("You get") #=> "You reach down and grab a sword and"
def matchbefore(*strings)
  strings.flatten!
  unless (script = Script.current) then echo("An unknown script thread tried to fetch a game line from the queue, but Lich can't process the call without knowing which script is calling! Aborting..."); Thread.current.kill; return false end
  if strings.empty? then echo("matchbefore without any strings to wait for!"); return false end
  regexpstr = strings.join('|')
  loop { if (script.gets) =~ /#{regexpstr}/ then return $`.to_s end }
end

# Waits for a game line matching a pattern and returns the text after the match.
#
# @param strings [Array<String, Regexp>] patterns to match
# @return [String] the text after the first match (via Ruby's $' special variable)
# @example
#   matchafter("You get") #=> " from the ground."
def matchafter(*strings)
  strings.flatten!
  unless (script = Script.current) then echo("An unknown script thread tried to fetch a game line from the queue, but Lich can't process the call without knowing which script is calling! Aborting..."); Thread.current.kill; return false end
  if strings.empty? then echo("matchafter without any strings to wait for!"); return end
  regexpstr = strings.join('|')
  loop { if (script.gets) =~ /#{regexpstr}/ then return $'.to_s end }
end

# Waits for a game line matching a pattern and returns both the text before and after the match.
#
# @param strings [Array<String, Regexp>] patterns to match
# @return [Array<String>] a two-element array: [text_before_match, text_after_match]
# @example
#   matchboth("You get") #=> ["You reach down and grab a sword and", " from the ground."]
def matchboth(*strings)
  strings.flatten!
  unless (script = Script.current) then echo("An unknown script thread tried to fetch a game line from the queue, but Lich can't process the call without knowing which script is calling! Aborting..."); Thread.current.kill; return false end
  if strings.empty? then echo("matchboth without any strings to wait for!"); return end
  regexpstr = strings.join('|')
  loop { if (script.gets) =~ /#{regexpstr}/ then break end }
  return [$`.to_s, $'.to_s]
end

# Waits for a game line matching a registered label+pattern or provided patterns, optionally jumping to a label.
#
# When called with no arguments, waits for a match against patterns registered by {#match};
# on match, jumps to the associated label via {#goto}. When called with arguments, waits for
# one of those patterns to match a game line and returns it.
#
# @param strings [Array<String, Regexp>] optional patterns to match immediately
# @return [String] the matched game line when arguments are provided
# @return [void] when matching queued patterns and jumping to a label
# @raise [SystemExit] when jumping to a label via {#goto}
# @example Wait for a registered pattern and jump
#   match :success, "You get"
#   matchwait #=> jumps to :success on match
# @example Wait for one of several patterns
#   matchwait("You get", "What were you")
def matchwait(*strings)
  unless (script = Script.current) then respond('--- matchwait: Unable to identify calling script.'); return false; end
  strings.flatten!
  unless strings.empty?
    regexpstr = strings.collect { |str| str.kind_of?(Regexp) ? str.source : str }.join('|')
    regexobj = /#{regexpstr}/
    while (line_in = script.gets)
      return line_in if line_in =~ regexobj
    end
  else
    strings = script.match_stack_strings
    labels = script.match_stack_labels
    regexpstr = /#{strings.join('|')}/i
    while (line_in = script.gets)
      if (mdata = regexpstr.match(line_in))
        jmp = labels[strings.index(mdata.to_s) || strings.index(strings.find { |str| line_in =~ /#{str}/i })]
        script.match_stack_clear
        goto jmp
      end
    end
  end
end

# Waits for a game line matching a compiled regular expression.
#
# Unlike {#waitfor}, this method requires a Regexp object, not a string.
#
# @param regexp [Regexp] the compiled pattern to match
# @return [MatchData] the match result
# @raise [RuntimeError] if regexp is not a Regexp object
# @example
#   waitforre(/You get/) #=> MatchData for the matched line
def waitforre(regexp)
  unless (script = Script.current) then respond('--- waitforre: Unable to identify calling script.'); return false; end
  unless regexp.is_a?(Regexp) then echo("Script error! You have given 'waitforre' something to wait for, but it isn't a Regular Expression! Use 'waitfor' if you want to wait for a string."); sleep 1; return nil end
  regobj = regexp.match(script.gets) until regobj
end

# Waits for a game line matching one of several string patterns.
#
# Patterns are joined with OR and matched case-insensitively. Special handling:
# WizardScript receives the raw line when given a single ">" argument.
#
# @param strings [Array<String>] patterns to match; at least one is required
# @return [String] the matched game line
# @return [false] if no patterns are provided
# @example Wait for one of two responses
#   waitfor("You get", "What were you") #=> "You get the sword."
# @example Wait for any line in a WizardScript
#   waitfor(">")
def waitfor(*strings)
  unless (script = Script.current) then respond('--- waitfor: Unable to identify calling script.'); return false; end
  strings.flatten!
  if (script.is_a?(WizardScript)) and (strings.length == 1) and (strings.first.strip == '>')
    return script.gets
  end

  if strings.empty?
    echo 'waitfor: no string to wait for'
    return false
  end
  regexpstr = strings.join('|')
  while true
    line_in = script.gets
    if (line_in =~ /#{regexpstr}/i) then return line_in end
  end
end

# Clears the script buffer and waits for the next game line.
#
# @return [String] the next game line after clearing the buffer
# @example
#   wait #=> next unread line from the game
def wait
  unless (script = Script.current) then respond('--- wait: unable to identify calling script.'); return false; end
  script.clear
  return script.gets
end

# Returns the next available game line from the script's buffer.
#
# Blocks until a line is available.
#
# @return [String] the next game line
# @example
#   get #=> "You stand up."
def get
  Script.current.gets
end

# Returns the next available game line without blocking, or nil if none is available.
#
# @return [String, nil] the next game line, or nil if the buffer is empty
# @example
#   get? #=> "You stand up." or nil
def get?
  Script.current.gets?
end

# Returns lines from the script's history buffer, optionally filtered and limited.
#
# Defaults to recent history; with a numeric first argument, returns that many most-recent lines.
# Subsequent string arguments filter results by pattern. The `core` flag allows internal calls
# to bypass script identification, and strips markup from non-XML-aware scripts.
#
# @param lines [Array<String, Integer>] optional line count (Integer) followed by optional filter patterns (String)
# @param core [Boolean] internal flag; when true, allows reget to run without a calling script
# @return [Array<String>] matching lines from history, or nil if empty
# @return [nil] when no matches are found
# @example Get the last 5 lines from history
#   reget(5)
# @example Get the last 10 lines containing a word
#   reget(10, "sword")
# @example Get any recent line matching a pattern
#   reget("You get")
def reget(*lines, core: false)
  unless (script = Script.current) || core.eql?(true)
    respond('--- reget: Unable to identify calling script.')
    return false
  end
  lines.flatten!
  if caller.find { |c| c =~ /regetall/ }
    history = ($_SERVERBUFFER_.history + $_SERVERBUFFER_).join("\n")
  else
    history = $_SERVERBUFFER_.dup.join("\n")
  end
  unless script&.want_downstream_xml || core.eql?(true)
    # Saga-identity <room> blocks get the legacy layout first, as in strip_xml,
    # so reget returns the same room lines in both stream dialects.
    history = Lich::Common::RoomBlock.legacy_shape(history)
    history.gsub!(/<pushStream id=["'](?:spellfront|inv|bounty|society)["'][^>]*\/>.*?<popStream[^>]*>/m, '')
    history.gsub!(/<stream id="Spells">.*?<\/stream>/m, '')
    history.gsub!(/<(compDef|inv|component|right|left|spell|prompt)[^>]*>.*?<\/\1>/m, '')
    history.gsub!(Lich::Common::Markup::ANY_TAG, '')
    history.gsub!('&gt;', '>')
    history.gsub!('&lt;', '<')
  end
  history = history.split("\n").delete_if { |line| line.nil? or line.empty? or line =~ /^[\r\n\s\t]*$/ }
  if lines.first.kind_of?(Numeric) or lines.first.to_i.nonzero?
    history = history[-([lines.shift.to_i, history.length].min)..-1]
  end
  unless lines.empty? or lines.nil?
    regex = /#{lines.join('|')}/i
    history = history.find_all { |line| line =~ regex }
  end
  if history.empty?
    nil
  else
    history
  end
end

# Returns lines from the full script history, including the history buffer and current buffer.
#
# Arguments are the same as {#reget}; this method adds the history buffer to the search scope.
#
# @param lines [Array<String, Integer>] optional line count followed by optional filter patterns
# @return [Array<String>] matching lines from full history, or nil if empty
# @example Get the last 100 lines from the entire history
#   regetall(100)
def regetall(*lines)
  reget(*lines)
end

# Sends multiple commands in sequence, one per game interaction.
#
# Flattens and compacts the command list before sending.
#
# @param cmds [Array<String>] commands to send
# @return [void]
# @example Send three commands
#   multifput("stand", "go archway", "get sword")
def multifput(*cmds)
  cmds.flatten.compact.each { |cmd| fput(cmd) }
end

# Sends a command and waits for the game's reply, resending it when the
# game refuses it for a reason that passes: a roundtime ("...wait 3
# seconds."), type-ahead, a stun or web, or a failed attempt to stand (fput
# sends 'stand' first). The reply line it returns is put back at the front
# of the script's downstream buffer.
#
# Options go in a trailing Hash, after any patterns.
#
# @param message [String] the command to send
# @param waitingfor [Array<String, Regexp, Hash>] patterns, any of which the
#   reply must match (otherwise fput resends after a second; none: any reply
#   that is not a refusal), then optionally the options Hash
# @option waitingfor [Numeric] :timeout seconds with no game response before
#   giving up (60; 0 disables, the original behavior)
# @option waitingfor [Integer, nil] :max_resends how many times a refusal may
#   trigger a resend before giving up (nil, the original: unbounded)
# @option waitingfor [#call, nil] :interrupt called with no arguments on
#   every wait and before every resend; a truthy result ends the send at once
# @option waitingfor [#call, nil] :on_send called with the command (a String:
#   the message, a resend of it, or 'stand') just before each send, after
#   fput has cleared the script's buffer; Util.capture_command uses it to
#   restart its capture on each send
# @option waitingfor [Boolean] :resend_transient on a transient refusal that
#   is not a stun or a web (a "can't seem", "don't seem"), resend after a
#   quarter second instead of giving up (false, the original; bigshot's
#   bs_put resends)
# @option waitingfor [Symbol] :failures :false (the original: every failure
#   returns false) or :symbol, to tell failures apart
# @return [String] the reply line, when no patterns were given
# @return [String, Regexp] the pattern the reply matched, when patterns were
#   given
# @return [false] on any failure, by default; also when no script is running
# @return [Symbol] with failures: :symbol, the failure: :no_response,
#   :too_many_resends, :interrupted, :dead or :refused
# @raise [ArgumentError] if :interrupt or :on_send is not callable
# @example Wait for one of two replies, giving up after 10 seconds
#   fput('get sword', /You get/, /What were you/, timeout: 10)
# @example Count every send, resends included
#   sends = 0
#   fput('stand', on_send: ->(_command) { sends += 1 })
def fput(message, *waitingfor)
  unless (script = Script.current) then respond('--- waitfor: Unable to identify calling script.'); return false; end
  waitingfor.flatten!

  options = (waitingfor.pop if waitingfor.last.is_a?(Hash)) || {}
  option = ->(key) { options[key] || options[key.to_s] }
  timeout = option.call(:timeout) || 60
  max_resends = option.call(:max_resends)
  interrupt = option.call(:interrupt)
  unless interrupt.nil? || interrupt.respond_to?(:call)
    raise ArgumentError, "fput: interrupt: must respond to call"
  end
  on_send = option.call(:on_send)
  unless on_send.nil? || on_send.respond_to?(:call)
    raise ArgumentError, "fput: on_send: must respond to call"
  end
  send_command = lambda do |command|
    on_send&.call(command)
    put(command)
  end
  resend_transient = option.call(:resend_transient) ? true : false
  symbols = option.call(:failures) == :symbol
  fail_with = ->(reason) { symbols ? reason : false }
  interrupted = -> { interrupt && interrupt.call ? true : false }
  # With an interrupt, sleep in slices so it lands within a tenth of a
  # second; without one, the plain sleep of before. True when interrupted.
  wait = lambda do |seconds|
    if interrupt.nil?
      Script.execution_sleep(seconds)
      return false
    end
    slices = (seconds / 0.1).ceil
    slices.times do
      return true if interrupted.call

      Script.execution_sleep(0.1)
    end
    # once more after the last slice, so a deadline that passed during the
    # wait stops the resend that follows it
    interrupted.call
  end
  resends = 0
  # true after 'stand' went out and before its reply came back; the reply
  # is not the answer to message, so message goes out again on top of it
  standing = false
  # a refusal that asks for a resend: false when the cap allows it
  over_cap = lambda do
    resends += 1
    !max_resends.nil? && resends > max_resends
  end

  clear
  send_command.call(message)

  timer = Time.now
  loop do
    string = get?

    if string.nil?
      return fail_with.call(:interrupted) if interrupted.call

      if timeout > 0 && (Time.now - timer > timeout)
        echo "fput: No game response for #{timeout}s to '#{message}'"
        return fail_with.call(:no_response)
      end
      pause 0.1
      next
    end

    timer = Time.now # Reset timeout on any game response

    if (wait_match = Lich::Common::WAIT_RESPONSE_PATTERN.match(string))
      return fail_with.call(:too_many_resends) if over_cap.call

      hold_up = wait_match[:seconds].to_i
      return fail_with.call(:interrupted) if wait.call(hold_up)

      standing = false
      clear
      send_command.call(message)
      next
    elsif string =~ /^You.+struggle.+stand/
      # stand in this frame, under the same cap and interrupt, instead of
      # a nested fput('stand') that started its own count and could not
      # be interrupted; a persistent struggle recursed until the stack
      # gave out
      return fail_with.call(:too_many_resends) if over_cap.call
      return fail_with.call(:interrupted) if interrupted.call

      standing = true
      clear
      send_command.call('stand')
      next
    elsif string =~ /stunned|can't do that while|cannot seem|^(?!You rummage).*can't seem|don't seem|Sorry, you may only type ahead/
      if dead?
        echo "You're dead...! You can't do that!"
        Script.execution_sleep 1
        script.downstream_buffer.unshift(string)
        return fail_with.call(:dead)
      elsif checkstunned
        while checkstunned
          return fail_with.call(:interrupted) if interrupted.call

          Script.execution_sleep("0.25".to_f)
        end
      elsif checkwebbed
        while checkwebbed
          return fail_with.call(:interrupted) if interrupted.call

          Script.execution_sleep("0.25".to_f)
        end
      elsif string =~ /Sorry, you may only type ahead/
        return fail_with.call(:interrupted) if wait.call(1)
      elsif resend_transient
        return fail_with.call(:interrupted) if wait.call(0.25)
      else
        Script.execution_sleep 0.1
        script.downstream_buffer.unshift(string)
        return fail_with.call(:refused)
      end
      if over_cap.call
        script.downstream_buffer.unshift(string)
        return fail_with.call(:too_many_resends)
      end
      return fail_with.call(:interrupted) if interrupted.call

      standing = false
      clear
      send_command.call(message)
      next
    elsif standing
      # the reply to 'stand' ("You stand back up.", "You are already
      # standing"): message went unanswered, send it again
      return fail_with.call(:interrupted) if interrupted.call

      standing = false
      clear
      send_command.call(message)
      next
    else
      if waitingfor.empty?
        script.downstream_buffer.unshift(string)
        return string
      else
        if (foundit = waitingfor.find { |val| string =~ /#{val}/i })
          script.downstream_buffer.unshift(string)
          return foundit
        end
        return fail_with.call(:too_many_resends) if over_cap.call
        return fail_with.call(:interrupted) if wait.call(1)

        clear
        send_command.call(message)
        next
      end
    end
  end
end

# Sends one or more commands directly to the game server.
#
# Unlike {#fput}, this sends without waiting for a reply or handling refusals.
#
# @param messages [Array<String>] commands to send
# @return [void]
# @example Send a single command
#   put("stand")
# @example Send multiple commands
#   put("go archway", "get sword")
def put(*messages)
  messages.each { |message| Game.puts(message) }
end

# Requests an orderly Lich shutdown from a running script.
#
# This follows the explicit user-exit shutdown path and requests a game-server
# exit after local script teardown. The calling script is excluded from the
# script drain so it can finish the shutdown request.
#
# @return [Lich::Common::OrderlyShutdown::Result] shutdown result
def lich_shutdown
  current_script = Script.current
  source = current_script ? "script:#{current_script.name}" : :script

  Lich::Common::OrderlyShutdown.request_user_exit(
    source: source,
    current_script: current_script,
    server_exit_command: "#{$cmd_prefix}exit",
    active_sessions_lifecycle: (Lich::InternalAPI::ActiveSessions::Lifecycle if defined?(Lich::InternalAPI::ActiveSessions::Lifecycle))
  )
end

# Toggles quiet mode for the calling script's exit.
#
# When enabled, the script exits without sending its exit message to the game.
#
# @return [Boolean] the new quiet state (true if quiet, false if loud)
# @example
#   quiet_exit #=> true (exit will be quiet)
def quiet_exit
  script = Script.current
  script.quiet = !(script.quiet)
end

# Waits for a game line matching one of several patterns with exact word captures.
#
# The '?' in patterns is replaced with a word boundary capture; non-matching text in the
# pattern causes that pattern to be skipped. Captured groups are returned as an array,
# or as a single string if only one capture was matched.
#
# @param strings [Array<String>] patterns with '?' as placeholders for word captures
# @return [String] a single captured word if only one match occurred
# @return [Array<String>] all captured words from the matched pattern
# @example Match with a word capture
#   matchfindexact("You get the ?") #=> "sword"
# @example Multiple captures
#   matchfindexact("You get the ? from the ?") #=> ["sword", "ground"]
def matchfindexact(*strings)
  strings.flatten!
  unless (script = Script.current) then echo("An unknown script thread tried to fetch a game line from the queue, but Lich can't process the call without knowing which script is calling! Aborting..."); Thread.current.kill; return false end
  if strings.empty? then echo("error! 'matchfind' with no strings to look for!"); sleep 1; return false end
  looking = Array.new
  strings.each { |str| looking.push(str.gsub('?', '(\b.+\b)')) }
  if looking.empty? then echo("matchfind without any strings to wait for!"); return false end
  regexpstr = looking.join('|')
  while (line_in = script.gets)
    if (gotit = line_in.slice(/#{regexpstr}/))
      matches = Array.new
      looking.each_with_index { |str, idx|
        if gotit =~ /#{str}/i
          strings[idx].count('?').times { |n| matches.push(eval("$#{n + 1}")) }
        end
      }
      break
    end
  end
  if matches.length == 1
    return matches.first
  else
    return matches.compact
  end
end

# Waits for a game line matching one of several patterns with flexible text captures.
#
# The '?' in patterns is replaced with a (.+) capture group, matching any text.
# Matching is case-insensitive. Captured groups are returned as an array, or as a
# single string if only one capture was matched.
#
# @param strings [Array<String>] patterns with '?' as placeholders for flexible captures
# @return [String] a single captured value if only one match occurred
# @return [Array<String>] all captured values from the matched pattern
# @example Match with a flexible capture
#   matchfind("You get ?") #=> "a sword from the ground"
# @example Multiple captures
#   matchfind("You get ? and you give it to ?") #=> ["a sword", "Pibald"]
def matchfind(*strings)
  regex = /#{strings.flatten.join('|').gsub('?', '(.+)')}/i
  unless (script = Script.current)
    respond "Unknown script is asking to use matchfind!  Cannot process request without identifying the calling script; killing this thread."
    Thread.current.kill
  end
  while true
    if (reobj = regex.match(script.gets))
      ret = reobj.captures.compact
      if ret.length < 2
        return ret.first
      else
        return ret
      end
    end
  end
end

# Waits for a game line matching one of several patterns with word-character captures.
#
# The '?' in patterns is replaced with a ([\w\d]+) capture group, matching word characters
# and digits only (no spaces or punctuation). Matching is case-insensitive. Captured groups
# are returned as an array, or as a single string if only one capture was matched.
#
# @param strings [Array<String>] patterns with '?' as placeholders for word-character captures
# @return [String] a single captured word if only one match occurred
# @return [Array<String>] all captured words from the matched pattern
# @example Match with word-character captures
#   matchfindword("You get the ?") #=> "sword"
# @example Multiple word captures
#   matchfindword("You give the ? to ?") #=> ["sword", "Pibald"]
def matchfindword(*strings)
  regex = /#{strings.flatten.join('|').gsub('?', '([\w\d]+)')}/i
  unless (script = Script.current)
    respond "Unknown script is asking to use matchfindword!  Cannot process request without identifying the calling script; killing this thread."
    Thread.current.kill
  end
  while true
    if (reobj = regex.match(script.gets))
      ret = reobj.captures.compact
      if ret.length < 2
        return ret.first
      else
        return ret
      end
    end
  end
end

# Sends messages to all scripts listening for downstream data.
#
# Distributes the message to every script's downstream buffer via Script.new_downstream.
#
# @param messages [Array<String>] messages to broadcast
# @return [true]
# @example
#   send_scripts("The sword broke!", "Run away!")
def send_scripts(*messages)
  messages.flatten!
  messages.each { |message|
    Script.new_downstream(message)
  }
  true
end

# Toggles whether this script receives XML status tags or plain text downstream.
#
# When tags are enabled, the script receives XML status elements alongside game output.
# When disabled (default), the script receives plain text only. Calling with no argument
# toggles the current state.
#
# @param onoff [String] "on" to enable tags, "off" to disable, "none" to toggle
# @return [void]
# @example Enable XML status tags
#   status_tags("on")
# @example Toggle the current state
#   status_tags()
def status_tags(onoff = "none")
  script = Script.current
  if onoff == "on"
    script.want_downstream = false
    script.want_downstream_xml = true
    echo("Status tags will be sent to this script.")
  elsif onoff == "off"
    script.want_downstream = true
    script.want_downstream_xml = false
    echo("Status tags will no longer be sent to this script.")
  elsif script.want_downstream_xml
    script.want_downstream = true
    script.want_downstream_xml = false
  else
    script.want_downstream = false
    script.want_downstream_xml = true
  end
end

# Sends text to the main frontend and every attached detachable frontend,
# escaped for frontends that need it, and to scripts watching script output.
#
# @param first [String, Array<String>] a line, or lines
# @param messages [Array<String>] more lines
# @return [nil] always, so a method that ends with respond returns nil
#   whether or not any frontend is attached or a write fails
def respond(first = "", *messages)
  str = ''
  begin
    if first.is_a?(Array)
      first.flatten.each { |ln| str += sprintf("%s\r\n", ln.to_s.chomp) }
    else
      str += sprintf("%s\r\n", first.to_s.chomp)
    end
    messages.flatten.each { |message| str += sprintf("%s\r\n", message.to_s.chomp) }
    str.split(/\r?\n/).each { |line| Script.new_script_output(line); Buffer.update(line, Buffer::SCRIPT_OUTPUT) }
    # str.gsub!(/\r?\n/, "\r\n") if $frontend == 'genie'
    if Frontend.supports_mono?
      str = "<output class=\"mono\"/>\r\n#{Lich::Common::XmlEntities.encode(str)}<output class=\"\"/>\r\n"
    elsif Frontend.client.eql?('profanity')
      str = Lich::Common::XmlEntities.encode(str)
    end
    $_CLIENT_.puts_main_stream(str) if $_CLIENT_&.alive?
    detachable_clients_respond(str)
  rescue => e
    Lich.log "error: respond: #{e}\n\t#{e.backtrace.first}"
  end
  nil
end

# Like respond, but sends the text as is, without escaping, so it can carry
# frontend markup.
#
# @param first [String, Array<String>] a line, or lines
# @param messages [Array<String>] more lines
# @return [nil] always, so a method that ends with _respond (or with
#   Lich::Messaging.msg, which calls it) returns nil
def _respond(first = "", *messages)
  str = ''
  begin
    if first.is_a?(Array)
      first.flatten.each { |ln| str += sprintf("%s\r\n", ln.to_s.chomp) }
    else
      str += sprintf("%s\r\n", first.to_s.chomp)
    end
    # str.gsub!(/\r?\n/, "\r\n") if $frontend == 'genie'
    messages.flatten.each { |message| str += sprintf("%s\r\n", message.to_s.chomp) }
    str.split(/\r?\n/).each { |line| Script.new_script_output(line); Buffer.update(line, Buffer::SCRIPT_OUTPUT) }
    $_CLIENT_.puts_main_stream(str) if $_CLIENT_&.alive?
    detachable_clients_respond(str)
  rescue => e
    Lich.log "error: _respond: #{e}\n\t#{e.backtrace.first}"
  end
  nil
end

# Calculates mana regeneration rate for a noded character (GemStone IV only).
#
# Returns 0 for DragonRealms. For GemStone, computes the base 25% noded regeneration
# bonus plus bonuses from the character's spell manipulation and elemental manipulation
# skills based on profession.
#
# @return [Integer] mana per pulse, or 0 for DragonRealms
# @note Requires GemStone IV; this is not used by DragonRealms
def noded_pulse
  unless XMLData.game =~ /DR/
    if Stats.prof =~ /warrior|rogue|sorcerer/i
      stats = [Skills.smc.to_i, Skills.emc.to_i]
    elsif Stats.prof =~ /empath|bard/i
      stats = [Skills.smc.to_i, Skills.mmc.to_i]
    elsif Stats.prof =~ /wizard/i
      stats = [Skills.emc.to_i, 0]
    elsif Stats.prof =~ /paladin|cleric|ranger/i
      stats = [Skills.smc.to_i, 0]
    else
      stats = [0, 0]
    end
    return (XMLData.max_mana * 25 / 100) + (stats.max / 10) + (stats.min / 20)
  else
    return 0 # this method is not used by DR
  end
end

# Calculates mana regeneration rate for an unnoded character (GemStone IV only).
#
# Returns 0 for DragonRealms. For GemStone, computes the base 15% unnoded regeneration
# bonus plus bonuses from the character's spell manipulation and elemental manipulation
# skills based on profession.
#
# @return [Integer] mana per pulse, or 0 for DragonRealms
# @note Requires GemStone IV; this is not used by DragonRealms
def unnoded_pulse
  unless XMLData.game =~ /DR/
    if Stats.prof =~ /warrior|rogue|sorcerer/i
      stats = [Skills.smc.to_i, Skills.emc.to_i]
    elsif Stats.prof =~ /empath|bard/i
      stats = [Skills.smc.to_i, Skills.mmc.to_i]
    elsif Stats.prof =~ /wizard/i
      stats = [Skills.emc.to_i, 0]
    elsif Stats.prof =~ /paladin|cleric|ranger/i
      stats = [Skills.smc.to_i, 0]
    else
      stats = [0, 0]
    end
    return (XMLData.max_mana * 15 / 100) + (stats.max / 10) + (stats.min / 20)
  else
    return 0 # this method is not used by DR
  end
end

require_relative File.join(LIB_DIR, "stash.rb")
require File.join(LIB_DIR, 'common', 'xml_entities.rb')

# Waits for roundtime, then stashes both hands to default storage via Stash.
#
# A convenience wrapper that empties both right and left hands in sequence.
#
# @return [void]
# @see #empty_right_hand
# @see #empty_left_hand
def empty_hands
  waitrt?
  Lich::Stash::stash_hands(both: true)
end

# Stashes the hand with the most wounds/scars, favoring the left hand if equal.
#
# Examines wound and scar counts on both arms and hands, and stashes whichever side
# is least injured (3+ total damage means that side is considered unavailable).
# If both hands are healthy, stashes the right hand first.
#
# @return [void]
# @see #empty_right_hand
# @see #empty_left_hand
def empty_hand
  right_hand = GameObj.right_hand
  left_hand = GameObj.left_hand

  unless (right_hand.id.nil? and ([Wounds.rightArm, Wounds.rightHand, Scars.rightArm, Scars.rightHand].max < 3)) or (left_hand.id.nil? and ([Wounds.leftArm, Wounds.leftHand, Scars.leftArm, Scars.leftHand].max < 3))
    if right_hand.id and ([Wounds.rightArm, Wounds.rightHand, Scars.rightArm, Scars.rightHand].max < 3 or [Wounds.leftArm, Wounds.leftHand, Scars.leftArm, Scars.leftHand].max == 3)
      waitrt?
      Lich::Stash::stash_hands(right: true)
    else
      waitrt?
      Lich::Stash::stash_hands(left: true)
    end
  end
end

# Waits for roundtime, then stashes the right hand to default storage via Stash.
#
# @return [void]
# @see #empty_hands
# @see #empty_hand
def empty_right_hand
  waitrt?
  Lich::Stash::stash_hands(right: true)
end

# Waits for roundtime, then stashes the left hand to default storage via Stash.
#
# @return [void]
# @see #empty_hands
# @see #empty_hand
def empty_left_hand
  waitrt?
  Lich::Stash::stash_hands(left: true)
end

# Waits for roundtime, then equips both hands from default storage via Stash.
#
# A convenience wrapper that fills both hands in sequence.
#
# @return [void]
# @see #fill_right_hand
# @see #fill_left_hand
def fill_hands
  waitrt?
  Lich::Stash::equip_hands(both: true)
end

# Waits for roundtime, then equips both hands from default storage via Stash.
#
# Without arguments, equips both hands (same as #fill_hands).
#
# @return [void]
# @see #fill_hands
# @see #fill_right_hand
# @see #fill_left_hand
def fill_hand
  waitrt?
  Lich::Stash::equip_hands()
end

# Waits for roundtime, then equips the right hand from default storage via Stash.
#
# @return [void]
# @see #fill_hands
# @see #fill_hand
def fill_right_hand
  waitrt?
  Lich::Stash::equip_hands(right: true)
end

# Waits for roundtime, then equips the left hand from default storage via Stash.
#
# @return [void]
# @see #fill_hands
# @see #fill_hand
def fill_left_hand
  waitrt?
  Lich::Stash::equip_hands(left: true)
end

# Sends a command and retries until the given success pattern appears.
#
# Automatically handles common refusals and state changes: waits out roundtime,
# stun, web, unconsciousness, type-ahead, restraint (web), and lullabye effects.
# Keeps resending the command until a line matching success_line is received.
#
# @param action [String] the command to send
# @param success_line [Regexp, String] the pattern indicating success
# @return [String] the success line
# @example Wait until standing
#   dothis("stand", /You stand|already standing/)
def dothis(action, success_line)
  loop {
    Script.current.clear
    put action
    loop {
      line = get
      if line =~ success_line
        return line
      elsif (wait_match = Lich::Common::WAIT_RESPONSE_PATTERN.match(line))
        if wait_match[:seconds].to_i > 1
          Script.execution_sleep(wait_match[:seconds].to_i - 0.5)
        else
          Script.execution_sleep 0.3
        end
        break
      elsif line == 'Sorry, you may only type ahead 1 command.'
        Script.execution_sleep 1
        break
      elsif line == 'You are still stunned.'
        wait_while { stunned? }
        break
      elsif line == 'That is impossible to do while unconscious!'
        100.times {
          unless (line = get?)
            Script.execution_sleep 0.1
          else
            break if line =~ /Your thoughts slowly come back to you as you find yourself lying on the ground\.  You must have been sleeping\.$|^You wake up from your slumber\.$/
          end
        }
        break
      elsif line == "You don't seem to be able to move to do that."
        100.times {
          unless (line = get?)
            Script.execution_sleep 0.1
          else
            break if line == 'The restricting force that envelops you dissolves away.'
          end
        }
        break
      elsif line == "You can't do that while entangled in a web."
        wait_while { checkwebbed }
        break
      elsif line == 'You find that impossible under the effects of the lullabye.'
        100.times {
          unless (line = get?)
            Script.execution_sleep 0.1
          else
            # fixme
            break if line == 'You shake off the effects of the lullabye.'
          end
        }
        break
      end
    }
  }
end

# @param interrupt [#call, nil] checked on every read; true ends the wait
#   at once and returns nil, the way a timeout does
def dothistimeout(action, timeout, success_line, interrupt: nil)
  end_time = Time.now.to_f + timeout
  line = nil
  loop {
    Script.current.clear
    put action unless action.nil?
    loop {
      return nil if interrupt && interrupt.call

      line = get?
      if line.nil?
        Script.execution_sleep 0.1
      elsif line =~ success_line
        return line
      elsif (wait_match = Lich::Common::WAIT_RESPONSE_PATTERN.match(line))
        if wait_match[:seconds].to_i > 1
          Script.execution_sleep(wait_match[:seconds].to_i - 0.5)
        else
          Script.execution_sleep 0.3
        end
        end_time = Time.now.to_f + timeout
        break
      elsif line == 'Sorry, you may only type ahead 1 command.'
        Script.execution_sleep 1
        end_time = Time.now.to_f + timeout
        break
      elsif line == 'You are still stunned.'
        wait_while { stunned? }
        end_time = Time.now.to_f + timeout
        break
      elsif line == 'That is impossible to do while unconscious!'
        100.times {
          unless (line = get?)
            Script.execution_sleep 0.1
          else
            break if line =~ /Your thoughts slowly come back to you as you find yourself lying on the ground\.  You must have been sleeping\.$|^You wake up from your slumber\.$/
          end
        }
        break
      elsif line == "You don't seem to be able to move to do that."
        100.times {
          unless (line = get?)
            Script.execution_sleep 0.1
          else
            break if line == 'The restricting force that envelops you dissolves away.'
          end
        }
        break
      elsif line == "You can't do that while entangled in a web."
        wait_while { checkwebbed }
        break
      elsif line == 'You find that impossible under the effects of the lullabye.'
        100.times {
          unless (line = get?)
            Script.execution_sleep 0.1
          else
            # fixme
            break if line == 'You shake off the effects of the lullabye.'
          end
        }
        break
      end
      if Time.now.to_f >= end_time
        return nil
      end
    }
  }
end

$link_highlight_start = ''
$link_highlight_end = ''
$speech_highlight_start = ''
$speech_highlight_end = ''

require File.join(LIB_DIR, 'common', 'room_block.rb')
require File.join(LIB_DIR, 'common', 'markup.rb')

# Frontend markup translation lives in Lich::Common::Markup. These six names
# stay global because scripts in the wild call them unqualified.

# Converts Genie markup to Saga/Monolithic format.
#
# Delegates to Lich::Common::Markup#fb_to_sf.
#
# @param line [String] text with Genie markup
# @return [String] the converted text
# @see Lich::Common::Markup.fb_to_sf
def fb_to_sf(line)
  Lich::Common::Markup.fb_to_sf(line)
end

# Converts Saga/Monolithic markup to Wizard format.
#
# Delegates to Lich::Common::Markup#sf_to_wiz.
#
# @param line [String] text with Saga/Monolithic markup
# @param bypass_multiline [Boolean] whether to skip multiline processing (default false)
# @return [String] the converted text
# @see Lich::Common::Markup.sf_to_wiz
def sf_to_wiz(line, bypass_multiline: false)
  Lich::Common::Markup.sf_to_wiz(line, bypass_multiline: bypass_multiline)
end

# See Lich::Common::Markup.strip_xml for the multiline contract.
#
# @note nil is a normal return, not an error. Callers commonly feed the
#   result straight to String#split; that is safe because NilClass#split is
#   patched to return [] (see lib/common/class_exts/nilclass.rb).
def strip_xml(line, type: nil)
  Lich::Common::Markup.strip_xml(line, type: type)
end

# .dup because markup.rb is frozen_string_literal and global_defs.rb never
# was: these returned mutable strings before the extraction, and a wild
# script appending to the result in place would now raise FrozenError. The
# copy keeps the global contract byte-identical *and* mutable.
def monsterbold_start
  Lich::Common::Markup.monsterbold_start.dup
end

# Returns a mutable copy of the monster boldface closing markup.
#
# Delegates to Lich::Common::Markup#monsterbold_end and duplicates the result
# so scripts can append to it without raising FrozenError.
#
# @return [String] the closing markup sequence
# @see #monsterbold_start
def monsterbold_end
  Lich::Common::Markup.monsterbold_end.dup
end

# Multiple frontends may attach to one persistent detachable listener. The
# legacy globals remain synchronized for scripts that inspect the primary or
# the current client list directly.
$_DETACHABLE_CLIENT_REGISTRY_ ||= Lich::Common::DetachableClientRegistry.new
$_DETACHABLE_CLIENTS_ ||= []
$_DETACHABLE_CLIENT_ ||= nil
$_DETACHABLE_FRONTEND_PID_MUTEX_ ||= Mutex.new

# Synchronizes global detachable client registry variables.
#
# Updates $_DETACHABLE_CLIENTS_ and $_DETACHABLE_CLIENT_ from the registry
# so scripts inspecting the legacy globals see current state.
#
# @api private
# @return [void]
def sync_detachable_client_globals
  $_DETACHABLE_CLIENTS_ = $_DETACHABLE_CLIENT_REGISTRY_.snapshot
  $_DETACHABLE_CLIENT_ = $_DETACHABLE_CLIENT_REGISTRY_.primary
end

# Returns a snapshot of all currently attached detachable clients.
#
# @api private
# @return [Array] list of attached client objects
def detachable_clients_snapshot
  $_DETACHABLE_CLIENT_REGISTRY_.snapshot
end

# Returns the number of currently attached detachable clients.
#
# @api private
# @return [Integer] the count of attached clients
def detachable_client_count
  $_DETACHABLE_CLIENT_REGISTRY_.count
end

# Tests whether the given client is the primary detachable client.
#
# @api private
# @param client [Object] the client object to test
# @return [Boolean] true if this client is primary
def detachable_client_primary?(client)
  $_DETACHABLE_CLIENT_REGISTRY_.primary?(client)
end

# Updates the active session lifecycle with the listener's connection state.
#
# @api private
# @param connected [Boolean] true if the listener is now connected and accepting clients
# @return [void]
def detachable_listener_connected(connected)
  return unless $_DETACHABLE_LISTENER_

  Lich::InternalAPI::ActiveSessions::Lifecycle.update_listener(
    host: $_DETACHABLE_LISTENER_[:host],
    port: $_DETACHABLE_LISTENER_[:port],
    connected: connected
  )
rescue StandardError => e
  Lich.log "warning: detachable update_listener(#{connected}): #{e}"
end

# Registers a newly attached detachable client.
#
# Updates the registry, syncs global variables, and notifies the active session
# lifecycle if the registry transitioned from empty to non-empty.
#
# @api private
# @param client [Object] the client object to register
# @return [Object] the registered client
def detachable_client_register(client)
  became_nonempty = $_DETACHABLE_CLIENT_REGISTRY_.register(client)
  sync_detachable_client_globals
  detachable_listener_connected(true) if became_nonempty
  client
end

# Unregisters and removes a detachable client.
#
# Removes from the registry, syncs global variables, and notifies the active
# session lifecycle if the registry is now empty. If the unregistered client was
# the primary, applies the new primary's frontend PID.
#
# @api private
# @param client [Object] the client object to unregister
# @return [Boolean] true if the client was registered and removed
def detachable_client_unregister(client)
  previous_primary = $_DETACHABLE_CLIENT_REGISTRY_.primary
  removed, became_empty = $_DETACHABLE_CLIENT_REGISTRY_.unregister(client)
  sync_detachable_client_globals
  detachable_listener_connected(false) if removed && became_empty
  detachable_client_apply_frontend_pid if removed && !previous_primary.equal?($_DETACHABLE_CLIENT_REGISTRY_.primary)
  removed
end

# Points Frontend.pid at the PID the primary detachable client declared with
# SET_FRONTEND_PID. When the primary declared none, or no client is attached,
# it goes back to the frontend Lich launched, or to 0 (none) without one, so
# Frontend.refocus never targets a client that has gone. The mutex keeps a
# promotion and the promoted client's own declaration from overwriting each
# other with a stale value.
def detachable_client_apply_frontend_pid
  return unless defined?(Frontend)

  $_DETACHABLE_FRONTEND_PID_MUTEX_.synchronize do
    primary = $_DETACHABLE_CLIENT_REGISTRY_.primary
    declared = primary.declared_pid if primary.respond_to?(:declared_pid)
    if declared.to_i > 0
      Frontend.set_from_client(declared) unless Frontend.pid == declared
    else
      Frontend.pid = Frontend.launched_pid unless Frontend.pid.to_i == Frontend.launched_pid.to_i
    end
  end
end

# Sends output to all attached detachable clients.
#
# Iterates over a snapshot and handles per-client failures individually so that
# a socket error from one client does not starve others. Dead clients are unregistered.
#
# @api private
# @param string [String] the output to send
# @return [void]
def detachable_clients_respond(string)
  detachable_clients_snapshot.each do |client|
    unless client.alive?
      detachable_client_unregister(client)
      next
    end

    # Isolate per-client failures: a raise from one client's socket must not
    # abort the loop and starve the remaining attached clients of this output.
    # Mirrors the per-client rescue in detachable_clients_close.
    begin
      client.puts_main_stream(string)
    rescue StandardError => e
      Lich.log "warning: detachable_clients_respond: #{e}"
    end
    detachable_client_unregister(client) unless client.alive?
  end
end

# Closes all attached detachable client connections and unregisters them.
#
# Removes all clients from the registry atomically, syncs globals, and notifies
# the active session lifecycle if any were removed.
#
# @api private
# @return [Integer] the number of clients that were closed
def detachable_clients_close
  clients = $_DETACHABLE_CLIENT_REGISTRY_.remove_all
  sync_detachable_client_globals
  clients.each { |client| client.close rescue nil }
  detachable_listener_connected(false) unless clients.empty?
  detachable_client_apply_frontend_pid unless clients.empty?
  clients.length
end

# Send one newly attached frontend the game state it missed before attaching.
#
# Waiting for the login feed and sending are shared here; what goes into the
# push is owned by each game (Lich::Gemstone::DetachableClientInit and
# Lich::DragonRealms::DetachableClientInit, loaded by GameLoader). The unqualified
# DetachableClientInit resolves to the running game's module, since main.rb
# includes Lich::Gemstone or Lich::DragonRealms before the listener starts.
def detachable_client_send_init(client)
  # The wait confirms login and that enough of the initial feed has been parsed
  # to build the push. What counts as enough depends on the game's feed, so each
  # game module answers it with ready?. The module itself only exists once
  # GameLoader has loaded it, so keep waiting until then. Checked before
  # sleeping so an already logged-in session is not delayed.
  100.times do
    break if defined?(DetachableClientInit) && DetachableClientInit.ready?

    sleep 0.1
  end

  # GameLoader only loads the game modules once the server has identified the
  # game, so without them there is no feed to describe.
  unless defined?(DetachableClientInit)
    Lich.log 'warning: detachable_client_send_init: game modules not loaded, init push skipped'
    return
  end

  client.puts_main_stream(DetachableClientInit.init_string)
rescue StandardError => e
  Lich.log "error: detachable_client_send_init: #{e}\n\t#{e.backtrace.first}"
end

# Sends the player ID tag to a newly attached detachable client (Saga frontend).
#
# Waits up to 10 seconds for the player ID to be available from XMLData, then
# sends the XML tag if present and the client is still alive.
#
# @api private
# @param client [Object] the client to send to
# @return [void]
def detachable_client_send_player_id(client)
  tag = nil
  100.times do
    break if (tag = Frontend.player_id_tag(XMLData.player_id))

    sleep 0.1
  end
  client.puts_main_stream(tag) if tag && client.alive?
rescue StandardError => e
  Lich.log "error: detachable_client_send_player_id: #{e}\n\t#{e.backtrace.first}"
end

# Whether the attaching detachable client is the named frontend: the literal
# --NAME flag, or, in --without-frontend mode, the frontend main.rb resolved
# from any form (e.g. --frontend=saga) via resolve_headless_frontend.
def detachable_client_frontend?(name)
  return true if ARGV.any? { |argument| argument.casecmp?("--#{name}") }

  ARGV.include?('--without-frontend') && Frontend.client == name
end

# Main message loop for a newly attached detachable client.
#
# Sends initialization state, declares script list availability, and routes
# incoming client commands (SET_FRONTEND_PID, SET_FRONTEND_CAPS, user input).
# Closes on EOF or on a user exit command. Logs errors and always unregisters
# the client on exit.
#
# @api private
# @param client [Object] the client socket
# @return [void]
def handle_detachable_client(client)
  unless detachable_client_frontend?('genie') || detachable_client_frontend?('saga')
    Thread.new { detachable_client_send_init(client) }
  end
  Thread.new { detachable_client_send_player_id(client) } if detachable_client_frontend?('saga')
  # The script list goes out now when the session's set includes it, or once
  # the client declares script_list (https://github.com/elanthia-online/lich-5/wiki/Front-End-Script-List-Feed).
  Lich::Common::ScriptListFeed.client_ready(client)

  while (client_string = client.gets)
    # match, not match?: match? never sets the capture, which read back as PID 0.
    if (pid_match = client_string.match(/^SET_FRONTEND_PID\s+(\d+)\s*$/))
      # Recorded even when this client is not the primary one, so the PID can
      # be applied if it is promoted after the primary detaches.
      client.declared_pid = pid_match[1].to_i if client.respond_to?(:declared_pid=)
      detachable_client_apply_frontend_pid if detachable_client_primary?(client)
      next
    end
    # SET_FRONTEND_CAPS: the rich-stream rewrites this client handles itself
    # (https://github.com/elanthia-online/lich-5/wiki/Front-End-Capability-Declaration). Never sent to the game.
    next if Lich::Common::ClientCapabilities.declare(client, client_string)

    # Detachable exits run script shutdown inline, so the watchdog must be armed
    # before that potentially blocking path. Route through the shared dispatch so
    # the primary and detachable frontend exit paths stay identical; it applies
    # the same $cmd_prefix prefixing before matching.
    if Lich::Main::UserExitDispatch.dispatch_detachable_client(client_string, cmd_prefix: $cmd_prefix)
      break
    end
    client_string = "#{$cmd_prefix}#{client_string}"

    begin
      dispatch_client_input(client_string)
    rescue StandardError => e
      respond "--- Lich: error: client_thread: #{e}"
      respond e.backtrace.first
      Lich.log "error: client_thread: #{e}\n\t#{e.backtrace.join("\n\t")}"
    end
  end
  Lich::Common::ShutdownLog.info('detachable client disconnected')
rescue StandardError => e
  _respond "--- Lich: error: detachable client: #{e}"
  Lich.log "error: detachable_client_handler: #{e}\n\t#{e.backtrace.join("\n\t")}"
ensure
  client.close rescue nil
  detachable_client_unregister(client)
  # Mirror the connect-side "listening on" line so an operator sharing the
  # controlling terminal (for example a wrapper script that exec's a frontend)
  # sees which session dropped and from where. Emitted after unregister so the
  # attached count reflects the clients that remain.
  if $_DETACHABLE_LISTENER_
    session_name = Lich::Common::SessionLifecycle.resolve_session_name(
      argv: ARGV, account_character: (Lich::Common::Account.character rescue nil)
    )
    $stdout.puts Lich::Main::DetachableClientNotice.disconnected(
      name: session_name,
      host: $_DETACHABLE_LISTENER_[:host],
      port: $_DETACHABLE_LISTENER_[:port],
      attached: detachable_client_count
    ) rescue nil
  end
  Lich::Common::ShutdownLog.info("detachable client cleaned up (#{detachable_client_count} attached)")
end

# Routes client input through the dispatcher and executes the resulting command.
#
# Updates the idle timestamp, then dispatches the string (URL-decoding, etc.)
# and passes the result to do_client.
#
# @api private
# @param client_string [String] the raw client input
# @return [void]
def dispatch_client_input(client_string)
  Lich::Common::ClientInputDispatcher.dispatch(client_string) do |serialized_string|
    $_IDLETIMESTAMP_ = Time.now
    do_client(serialized_string)
  end
end

require File.join(LIB_DIR, 'common', 'client_commands', 'builtins.rb')

# Executes a client command or sends input to the game.
#
# Runs upstream hooks, then routes based on command prefix: prefixed commands
# dispatch to built-in handlers or script names; unprefixed lines go to the
# game server (or offline mode echo). Broadcasts the input to upstream listeners.
#
# @api private
# @param client_string [String] the command or input line
# @return [nil]
def do_client(client_string)
  client_string.strip!
  #   Buffer.update(client_string, Buffer::UPSTREAM)
  client_string = UpstreamHook.run(client_string)
  #   Buffer.update(client_string, Buffer::UPSTREAM_MOD)
  return nil if client_string.nil?

  if client_string =~ /^(?:<c>)?#{$lich_char_regex}(.+)$/
    cmd = $1
    # Built-in ;commands live in Lich::Common::ClientCommands, which matches
    # them in registration order and runs the first hit. Anything it does not
    # claim is a script name.
    unless Lich::Common::ClientCommands.dispatch(cmd)
      if cmd =~ /^([^\s]+)\s+(.+)/
        Script.start($1, $2)
      else
        Script.start(cmd)
      end
    end
  else
    if $offline_mode
      respond "--- Lich: offline mode: ignoring #{client_string}"
    else
      client_string = "#{$cmd_prefix}bbs" if Frontend.supports_gsl? and (client_string == "#{$cmd_prefix}\egbbk\n") # launch forum
      Game._puts client_string
    end
    $_CLIENTBUFFER_.push client_string
  end
  Script.new_upstream(client_string)
end

# Executes a block and logs any exception to the frontend and log file.
#
# Catches StandardError and all fatal exception types (SyntaxError, SystemExit,
# SecurityError, etc.) and formats them consistently for user display. Does not
# re-raise.
#
# @api private
# @yieldreturn [void]
# @return [void]
def report_errors(&block)
  begin
    block.call
  rescue
    respond "--- Lich: error: #{$!}\n\t#{$!.backtrace[0..1].join("\n\t")}"
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
  rescue SyntaxError
    respond "--- Lich: error: #{$!}\n\t#{$!.backtrace[0..1].join("\n\t")}"
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
  rescue SystemExit
    nil
  rescue SecurityError
    respond "--- Lich: error: #{$!}\n\t#{$!.backtrace[0..1].join("\n\t")}"
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
  rescue ThreadError
    respond "--- Lich: error: #{$!}\n\t#{$!.backtrace[0..1].join("\n\t")}"
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
  rescue SystemStackError
    respond "--- Lich: error: #{$!}\n\t#{$!.backtrace[0..1].join("\n\t")}"
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
  rescue StandardError
    respond "--- Lich: error: #{$!}\n\t#{$!.backtrace[0..1].join("\n\t")}"
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
  #  rescue ScriptError
  #    respond "--- Lich: error: #{$!}\n\t#{$!.backtrace[0..1].join("\n\t")}"
  #    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
  rescue LoadError
    respond "--- Lich: error: #{$!}\n\t#{$!.backtrace[0..1].join("\n\t")}"
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
  rescue NoMemoryError
    respond "--- Lich: error: #{$!}\n\t#{$!.backtrace[0..1].join("\n\t")}"
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
  rescue
    respond "--- Lich: error: #{$!}\n\t#{$!.backtrace[0..1].join("\n\t")}"
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
  end
end

# Echoes a deprecation message for obsolete alias commands.
#
# @api private
# @return [void]
def alias_deprecated
  # todo: add command reference, possibly add calling script
  echo "The alias command you're attempting to use is deprecated.  Fix your script."
end

## Alias block from Lich (needs further cleanup)

undef :abort if respond_to?(:abort)
alias :mana :checkmana
alias :mana? :checkmana
alias :max_mana :maxmana
alias :health :checkhealth
alias :health? :checkhealth
alias :spirit :checkspirit
alias :spirit? :checkspirit
alias :stamina :checkstamina
alias :stamina? :checkstamina
alias :stunned? :checkstunned
alias :bleeding? :checkbleeding
alias :reallybleeding? :alias_deprecated
alias :poisoned? :checkpoison
alias :diseased? :checkdisease
alias :dead? :checkdead
alias :hiding? :checkhidden
alias :hidden? :checkhidden
alias :hidden :checkhidden
alias :checkhiding :checkhidden
alias :invisible? :checkinvisible
alias :standing? :checkstanding
alias :kneeling? :checkkneeling
alias :sitting? :checksitting
alias :stance? :checkstance
alias :stance :checkstance
alias :joined? :checkgrouped
alias :checkjoined :checkgrouped
alias :group? :checkgrouped
alias :myname? :checkname
alias :active? :checkspell
alias :righthand? :checkright
alias :lefthand? :checkleft
alias :righthand :checkright
alias :lefthand :checkleft
alias :mind? :checkmind
alias :checkactive :checkspell
alias :forceput :fput
alias :send_script :send_scripts
alias :stop_scripts :stop_script
alias :kill_scripts :stop_script
alias :kill_script :stop_script
alias :fried? :checkfried
alias :saturated? :checksaturated
alias :webbed? :checkwebbed
alias :pause_scripts :pause_script
alias :roomdescription? :checkroomdescrip
alias :prepped? :checkprep
alias :checkprepared :checkprep
alias :unpause_scripts :unpause_script
alias :priority? :setpriority
alias :checkoutside :outside?
alias :toggle_status :status_tags
alias :encumbrance? :checkencumbrance
alias :bounty? :checkbounty

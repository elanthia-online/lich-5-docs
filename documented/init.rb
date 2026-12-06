# Lich5 carveout for init_db

#
# Report an error if Lich 4.4 data is found
#
if File.exist?("#{DATA_DIR}/lich.sav")
  Lich.log "error: Archaic Lich 4.4 configuration found: Please remove #{DATA_DIR}/lich.sav"
  Lich.msgbox(message: "error: Archaic Lich 4.4 configuration found: Please remove #{DATA_DIR}/lich.sav", icon: :error)
  exit
end

require_relative 'wine'

begin
  # stupid workaround for Windows
  # seems to avoid a 10 second lag when starting lnet, without adding a 10 second lag at startup
  require 'openssl'
  OpenSSL::PKey::RSA.new(512)
rescue LoadError
  nil # not required for basic Lich; however, lnet and repository scripts will fail without openssl
rescue
  nil
end

## The following should be deprecated with the direct-frontend-launch-method
## TODO: remove as part of chore/Remove unnecessary Win32 calls
## Temporarily reinstatated for DR

if (RUBY_PLATFORM =~ /mingw|win/i) and (RUBY_PLATFORM !~ /darwin/i)
  #
  # Windows API made slightly less annoying
  #
  require 'fiddle'
  require 'fiddle/import'
  # Windows API wrapper providing thin bindings to kernel32, user32, advapi32, and shell32 DLLs.
  #
  # This module offers methods to query processes, registry values, message boxes, and perform shell operations
  # on Windows platforms. It is loaded only when running on Windows (mingw or win platform detection).
  #
  # @api private
  # @see Kernel32
  # @see User32
  # @see Advapi32
  # @see Shell32
  module Win32
    # Size in bytes of a C char type, re-exported from Fiddle for use in struct packing.
    #
    # @return [Integer]
    SIZEOF_CHAR = Fiddle::SIZEOF_CHAR
    # Size in bytes of a C long type, re-exported from Fiddle for use in struct packing.
    #
    # @return [Integer]
    SIZEOF_LONG = Fiddle::SIZEOF_LONG
    # Windows ShellExecuteEx flag: do not close the process handle after execution.
    #
    # @return [Integer]
    SEE_MASK_NOCLOSEPROCESS = 0x00000040
    # Windows MessageBox style: show OK button only.
    #
    # @return [Integer]
    MB_OK = 0x00000000
    # Windows MessageBox style: show OK and Cancel buttons.
    #
    # @return [Integer]
    MB_OKCANCEL = 0x00000001
    # Windows MessageBox style: show Yes and No buttons.
    #
    # @return [Integer]
    MB_YESNO = 0x00000004
    # Windows MessageBox style: display an error icon.
    #
    # @return [Integer]
    MB_ICONERROR = 0x00000010
    # Windows MessageBox style: display a question icon.
    #
    # @return [Integer]
    MB_ICONQUESTION = 0x00000020
    # Windows MessageBox style: display a warning icon.
    #
    # @return [Integer]
    MB_ICONWARNING = 0x00000030
    IDIOK = 1
    IDICANCEL = 2
    IDIYES = 6
    IDINO = 7
    # Windows registry key access mask: request all access rights.
    #
    # @return [Integer]
    KEY_ALL_ACCESS = 0xF003F
    # Windows registry key access mask: permission to create a subkey.
    #
    # @return [Integer]
    KEY_CREATE_SUB_KEY = 0x0004
    # Windows registry key access mask: permission to enumerate subkeys.
    #
    # @return [Integer]
    KEY_ENUMERATE_SUB_KEYS = 0x0008
    # Windows registry key access mask: permission to query and read values.
    #
    # @return [Integer]
    KEY_EXECUTE = 0x20019
    # Windows registry key access mask: permission to request change notifications.
    #
    # @return [Integer]
    KEY_NOTIFY = 0x0010
    # Windows registry key access mask: permission to query values.
    #
    # @return [Integer]
    KEY_QUERY_VALUE = 0x0001
    # Windows registry key access mask: standard read permissions.
    #
    # @return [Integer]
    KEY_READ = 0x20019
    # Windows registry key access mask: permission to set values.
    #
    # @return [Integer]
    KEY_SET_VALUE = 0x0002
    # Windows registry key access mask: access the 32-bit view on 64-bit systems.
    #
    # @return [Integer]
    KEY_WOW64_32KEY = 0x0200
    # Windows registry key access mask: access the 64-bit view.
    #
    # @return [Integer]
    KEY_WOW64_64KEY = 0x0100
    # Windows registry key access mask: standard write permissions.
    #
    # @return [Integer]
    KEY_WRITE = 0x20006
    TokenElevation = 20
    TOKEN_QUERY = 8
    STILL_ACTIVE = 259
    SW_SHOWNORMAL = 1
    SW_SHOW = 5
    PROCESS_QUERY_INFORMATION = 1024
    PROCESS_VM_READ = 16
    HKEY_LOCAL_MACHINE = -2147483646
    REG_NONE = 0
    REG_SZ = 1
    REG_EXPAND_SZ = 2
    REG_BINARY = 3
    REG_DWORD = 4
    REG_DWORD_LITTLE_ENDIAN = 4
    REG_DWORD_BIG_ENDIAN = 5
    REG_LINK = 6
    REG_MULTI_SZ = 7
    REG_QWORD = 11
    REG_QWORD_LITTLE_ENDIAN = 11

    module Kernel32
      extend Fiddle::Importer
      dlload 'kernel32'
      extern 'int GetCurrentProcess()'
      extern 'int GetExitCodeProcess(int, int*)'
      extern 'int GetModuleFileName(int, void*, int)'
      extern 'int GetVersionEx(void*)'
      #         extern 'int OpenProcess(int, int, int)' # fixme
      extern 'int GetLastError()'
      extern 'int CreateProcess(void*, void*, void*, void*, int, int, void*, void*, void*, void*)'
    end

    # Returns the calling thread's last Windows system error code.
    #
    # @return [Integer] the error code from the last failed Windows API call
    # @api private
    def Win32.GetLastError
      return Kernel32.GetLastError()
    end

    # Creates a new child process on Windows.
    #
    # @param args [Hash] process creation parameters
    # @option args [String] :lpApplicationName the application to execute
    # @option args [String] :lpCommandLine command line to pass to the new process; duplicated internally
    # @option args [Integer] :lpProcessAttributes (nil) security descriptor for the process
    # @option args [Integer] :lpThreadAttributes (nil) security descriptor for the main thread
    # @option args [Boolean, Integer] :bInheritHandles whether child inherits parent handles; converted to 0 or 1
    # @option args [Integer] :dwCreationFlags process creation flags (e.g., CREATE_SUSPENDED)
    # @option args [Integer, Array] :lpEnvironment (nil) environment variables for the child
    # @option args [String] :lpCurrentDirectory starting directory for the child process
    # @option args [Integer] :hStdInput file handle or device for standard input
    # @option args [Integer] :hStdOutput file handle or device for standard output
    # @option args [Integer] :hStdError file handle or device for standard error
    # @return [Hash] with keys: :return (Boolean success), :hProcess, :hThread, :dwProcessId, :dwThreadId
    # @api private
    def Win32.CreateProcess(args)
      if args[:lpCommandLine]
        lpCommandLine = args[:lpCommandLine].dup
      else
        lpCommandLine = nil
      end
      if args[:bInheritHandles] == false
        bInheritHandles = 0
      elsif args[:bInheritHandles] == true
        bInheritHandles = 1
      else
        bInheritHandles = args[:bInheritHandles].to_i
      end
      if args[:lpEnvironment].is_a?(Array)
        # fixme
      end
      lpStartupInfo = [68, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
      lpStartupInfo_index = { :lpDesktop => 2, :lpTitle => 3, :dwX => 4, :dwY => 5, :dwXSize => 6, :dwYSize => 7, :dwXCountChars => 8, :dwYCountChars => 9, :dwFillAttribute => 10, :dwFlags => 11, :wShowWindow => 12, :hStdInput => 15, :hStdOutput => 16, :hStdError => 17 }
      for sym in [:lpDesktop, :lpTitle]
        if args[sym]
          args[sym] = "#{args[sym]}\0" unless args[sym][-1, 1] == "\0"
          lpStartupInfo[lpStartupInfo_index[sym]] = Fiddle::Pointer.to_ptr(args[sym]).to_i
        end
      end
      for sym in [:dwX, :dwY, :dwXSize, :dwYSize, :dwXCountChars, :dwYCountChars, :dwFillAttribute, :dwFlags, :wShowWindow, :hStdInput, :hStdOutput, :hStdError]
        if args[sym]
          lpStartupInfo[lpStartupInfo_index[sym]] = args[sym]
        end
      end
      lpStartupInfo = lpStartupInfo.pack('LLLLLLLLLLLLSSLLLL')
      lpProcessInformation = [0, 0, 0, 0,].pack('LLLL')
      r = Kernel32.CreateProcess(args[:lpApplicationName], lpCommandLine, args[:lpProcessAttributes], args[:lpThreadAttributes], bInheritHandles, args[:dwCreationFlags].to_i, args[:lpEnvironment], args[:lpCurrentDirectory], lpStartupInfo, lpProcessInformation)
      lpProcessInformation = lpProcessInformation.unpack('LLLL')
      return :return => (r > 0 ? true : false), :hProcess => lpProcessInformation[0], :hThread => lpProcessInformation[1], :dwProcessId => lpProcessInformation[2], :dwThreadId => lpProcessInformation[3]
    end

    #      Win32.CreateProcess(:lpApplicationName => 'Launcher.exe', :lpCommandLine => 'lich2323.sal', :lpCurrentDirectory => 'C:\\PROGRA~1\\SIMU')
    #      def Win32.OpenProcess(args={})
    #         return Kernel32.OpenProcess(args[:dwDesiredAccess].to_i, args[:bInheritHandle].to_i, args[:dwProcessId].to_i)
    #      end
    def Win32.GetCurrentProcess
      return Kernel32.GetCurrentProcess
    end

    # Retrieves the exit code of a process, or STILL_ACTIVE if still running.
    #
    # @param args [Hash] arguments
    # @option args [Integer] :hProcess handle to the process
    # @return [Hash] with keys: :return (Boolean success), :lpExitCode (Integer)
    # @api private
    def Win32.GetExitCodeProcess(args)
      lpExitCode = [0].pack('L')
      r = Kernel32.GetExitCodeProcess(args[:hProcess].to_i, lpExitCode)
      return :return => r, :lpExitCode => lpExitCode.unpack('L')[0]
    end

    # Retrieves the full path of an executable module.
    #
    # @param args [Hash] arguments
    # @option args [Integer] :hModule (0) module handle; 0 means the main executable
    # @option args [Integer] :nSize (256) buffer size in bytes; expanded as needed
    # @return [Hash] with keys: :return (Integer bytes read), :lpFilename (String path, NULs stripped)
    # @api private
    def Win32.GetModuleFileName(args = {})
      args[:nSize] ||= 256
      buffer = "\0" * args[:nSize].to_i
      r = Kernel32.GetModuleFileName(args[:hModule].to_i, buffer, args[:nSize].to_i)
      return :return => r, :lpFilename => buffer.gsub("\0", '')
    end

    # Queries the Windows OS version and service pack information.
    #
    # @return [Hash] with keys: :return (Boolean success), :dwOSVersionInfoSize, :dwMajorVersion,
    #   :dwMinorVersion, :dwBuildNumber, :dwPlatformId, :szCSDVersion (String), :wServicePackMajor,
    #   :wServicePackMinor, :wSuiteMask, :wProductType
    # @api private
    def Win32.GetVersionEx
      a = [156, 0, 0, 0, 0, ("\0" * 128), 0, 0, 0, 0, 0].pack('LLLLLa128SSSCC')
      r = Kernel32.GetVersionEx(a)
      a = a.unpack('LLLLLa128SSSCC')
      return :return => r, :dwOSVersionInfoSize => a[0], :dwMajorVersion => a[1], :dwMinorVersion => a[2], :dwBuildNumber => a[3], :dwPlatformId => a[4], :szCSDVersion => a[5].strip, :wServicePackMajor => a[6], :wServicePackMinor => a[7], :wSuiteMask => a[8], :wProductType => a[9]
    end

    # Fiddle bindings to user32.dll for message box display.
    #
    # @api private
    module User32
      extend Fiddle::Importer
      dlload 'user32'
      extern 'int MessageBox(int, char*, char*, int)'
    end

    # Displays a modal message box dialog on Windows.
    #
    # @param args [Hash] arguments
    # @option args [Integer] :hWnd parent window handle
    # @option args [String] :lpText message text to display
    # @option args [String] :lpCaption ("Lich v{LICH_VERSION}") dialog title
    # @option args [Integer] :uType button and icon style (e.g., MB_OK | MB_ICONINFORMATION)
    # @return [Integer] button clicked: IDIOK, IDICANCEL, IDIYES, or IDINO
    # @api private
    def Win32.MessageBox(args)
      args[:lpCaption] ||= "Lich v#{LICH_VERSION}"
      return User32.MessageBox(args[:hWnd].to_i, args[:lpText], args[:lpCaption], args[:uType].to_i)
    end

    # Fiddle bindings to advapi32.dll for registry and security token queries.
    #
    # @api private
    module Advapi32
      extend Fiddle::Importer
      dlload 'advapi32'
      extern 'int GetTokenInformation(int, int, void*, int, void*)'
      extern 'int OpenProcessToken(int, int, void*)'
      extern 'int RegOpenKeyEx(int, char*, int, int, void*)'
      extern 'int RegQueryValueEx(int, char*, void*, void*, void*, void*)'
      extern 'int RegSetValueEx(int, char*, int, int, char*, int)'
      extern 'int RegDeleteValue(int, char*)'
      extern 'int RegCloseKey(int)'
    end

    # Queries access token information, primarily to test for elevated privileges.
    #
    # @param args [Hash] arguments
    # @option args [Integer] :TokenHandle access token from OpenProcessToken
    # @option args [Integer] :TokenInformationClass information class; only TokenElevation is supported
    # @return [Hash, nil] with keys :return (Boolean success), :TokenIsElevated (Integer, non-zero if elevated);
    #   returns nil if TokenInformationClass is not TokenElevation
    # @api private
    def Win32.GetTokenInformation(args)
      if args[:TokenInformationClass] == TokenElevation
        token_information_length = SIZEOF_LONG
        token_information = [0].pack('L')
      else
        return nil
      end
      return_length = [0].pack('L')
      r = Advapi32.GetTokenInformation(args[:TokenHandle].to_i, args[:TokenInformationClass], token_information, token_information_length, return_length)
      if args[:TokenInformationClass] == TokenElevation
        return :return => r, :TokenIsElevated => token_information.unpack('L')[0]
      end
    end

    # Opens the access token for a process.
    #
    # @param args [Hash] arguments
    # @option args [Integer] :ProcessHandle handle to the process
    # @option args [Integer] :DesiredAccess token access mask (e.g., TOKEN_QUERY)
    # @return [Hash] with keys: :return (Boolean success), :TokenHandle (Integer)
    # @api private
    def Win32.OpenProcessToken(args)
      token_handle = [0].pack('L')
      r = Advapi32.OpenProcessToken(args[:ProcessHandle].to_i, args[:DesiredAccess].to_i, token_handle)
      return :return => r, :TokenHandle => token_handle.unpack('L')[0]
    end

    # Opens a registry key.
    #
    # @param args [Hash] arguments
    # @option args [Integer] :hKey parent key handle (e.g., HKEY_LOCAL_MACHINE)
    # @option args [String] :lpSubKey subkey path to open
    # @option args [Integer] :samDesired access mask (e.g., KEY_READ)
    # @return [Hash] with keys: :return (Integer error code, 0 on success), :phkResult (Integer key handle)
    # @api private
    def Win32.RegOpenKeyEx(args)
      phkResult = [0].pack('L')
      r = Advapi32.RegOpenKeyEx(args[:hKey].to_i, args[:lpSubKey].to_s, 0, args[:samDesired].to_i, phkResult)
      return :return => r, :phkResult => phkResult.unpack('L')[0]
    end

    # Queries the value of a registry entry, returning the data with appropriate type conversion.
    #
    # @param args [Hash] arguments
    # @option args [Integer] :hKey registry key handle
    # @option args [String] :lpValueName value name to query; defaults to the default value (0)
    # @return [Hash, nil] with keys: :return (Integer error code), :lpType (Integer registry data type),
    #   :lpcbData (Integer byte count), :lpData (String, Integer, Array, or nil based on type conversion);
    #   returns a Hash with only :return if the query fails
    # @api private
    def Win32.RegQueryValueEx(args)
      args[:lpValueName] ||= 0
      lpcbData = [0].pack('L')
      r = Advapi32.RegQueryValueEx(args[:hKey].to_i, args[:lpValueName], 0, 0, 0, lpcbData)
      if r == 0
        lpcbData = lpcbData.unpack('L')[0]
        lpData = String.new.rjust(lpcbData, "\x00")
        lpcbData = [lpcbData].pack('L')
        lpType = [0].pack('L')
        r = Advapi32.RegQueryValueEx(args[:hKey].to_i, args[:lpValueName], 0, lpType, lpData, lpcbData)
        lpType = lpType.unpack('L')[0]
        lpcbData = lpcbData.unpack('L')[0]
        if [REG_EXPAND_SZ, REG_SZ, REG_LINK].include?(lpType)
          lpData.gsub!("\x00", '')
        elsif lpType == REG_MULTI_SZ
          lpData = lpData.gsub("\x00\x00", '').split("\x00")
        elsif lpType == REG_DWORD
          lpData = lpData.unpack('L')[0]
        elsif lpType == REG_QWORD
          lpData = lpData.unpack('Q')[0]
        elsif lpType == REG_BINARY
          # fixme
        elsif lpType == REG_DWORD_BIG_ENDIAN
          # fixme
        else
          # fixme
        end
        return :return => r, :lpType => lpType, :lpcbData => lpcbData, :lpData => lpData
      else
        return :return => r
      end
    end

    # Sets a registry value with automatic type encoding.
    #
    # @param args [Hash] arguments
    # @option args [Integer] :hKey registry key handle
    # @option args [String] :lpValueName value name to set; defaults to the default value (0)
    # @option args [Integer] :dwType registry data type (REG_SZ, REG_DWORD, etc.)
    # @option args [String, Integer, Array] :lpData value data, type must match dwType
    # @return [Boolean, Integer] true or the Windows API return value on success; false if dwType is
    #   unsupported or lpData type does not match dwType
    # @api private
    def Win32.RegSetValueEx(args)
      if [REG_EXPAND_SZ, REG_SZ, REG_LINK].include?(args[:dwType]) and (args[:lpData].is_a?(String))
        lpData = args[:lpData].dup
        lpData.concat("\x00")
        cbData = lpData.length
      elsif (args[:dwType] == REG_MULTI_SZ) and (args[:lpData].is_a?(Array))
        lpData = args[:lpData].join("\x00").concat("\x00\x00")
        cbData = lpData.length
      elsif (args[:dwType] == REG_DWORD) and (args[:lpData].is_a?(Integer))
        lpData = [args[:lpData]].pack('L')
        cbData = 4
      elsif (args[:dwType] == REG_QWORD) and (args[:lpData].is_a?(Integer))
        lpData = [args[:lpData]].pack('Q')
        cbData = 8
      elsif args[:dwType] == REG_BINARY
        # fixme
        return false
      elsif args[:dwType] == REG_DWORD_BIG_ENDIAN
        # fixme
        return false
      else
        # fixme
        return false
      end
      args[:lpValueName] ||= 0
      return Advapi32.RegSetValueEx(args[:hKey].to_i, args[:lpValueName], 0, args[:dwType], lpData, cbData)
    end

    # Deletes a value from a registry key.
    #
    # @param args [Hash] arguments
    # @option args [Integer] :hKey registry key handle
    # @option args [String] :lpValueName value name to delete; defaults to the default value (0)
    # @return [Integer] Windows error code; 0 on success
    # @api private
    def Win32.RegDeleteValue(args)
      args[:lpValueName] ||= 0
      return Advapi32.RegDeleteValue(args[:hKey].to_i, args[:lpValueName])
    end

    # Closes an open registry key handle.
    #
    # @param args [Hash] arguments
    # @option args [Integer] :hKey registry key handle to close
    # @return [Integer] Windows error code; 0 on success
    # @api private
    def Win32.RegCloseKey(args)
      return Advapi32.RegCloseKey(args[:hKey])
    end

    # Fiddle bindings to shell32.dll for shell execution operations.
    #
    # @api private
    module Shell32
      extend Fiddle::Importer
      dlload 'shell32'
      extern 'int ShellExecuteEx(void*)'
      extern 'int ShellExecute(int, char*, char*, char*, char*, int)'
    end

    # Executes a file or launches an application via the shell, returning process information.
    #
    # @param args [Hash] arguments
    # @option args [String] :lpVerb action to perform (e.g., "open", "edit", "print")
    # @option args [String] :lpFile file or URL to execute or open
    # @option args [String] :lpParameters command-line arguments
    # @option args [String] :lpDirectory working directory
    # @option args [Integer] :fMask flags controlling the operation
    # @option args [Integer] :nShow window display mode (e.g., SW_SHOW, SW_HIDE)
    # @option args [Integer] :hwnd parent window handle
    # @option args [Integer] :hkeyClass registry class association key
    # @option args [Integer] :dwHotKey hot key to associate with the executed process
    # @option args [Integer] :hIcon icon to use for the window
    # @option args [Integer] :hMonitor monitor handle (Windows Vista+)
    # @return [Hash] with keys: :return (Integer), :hProcess (Integer, 0 if not in async mode),
    #   :hInstApp (Integer error code if return is 0)
    # @api private
    def Win32.ShellExecuteEx(args)
      #         struct = [ (SIZEOF_LONG * 15), 0, 0, 0, 0, 0, 0, SW_SHOWNORMAL, 0, 0, 0, 0, 0, 0, 0 ]
      struct = [(SIZEOF_LONG * 15), 0, 0, 0, 0, 0, 0, SW_SHOW, 0, 0, 0, 0, 0, 0, 0]
      struct_index = { :cbSize => 0, :fMask => 1, :hwnd => 2, :lpVerb => 3, :lpFile => 4, :lpParameters => 5, :lpDirectory => 6, :nShow => 7, :hInstApp => 8, :lpIDList => 9, :lpClass => 10, :hkeyClass => 11, :dwHotKey => 12, :hIcon => 13, :hMonitor => 13, :hProcess => 14 }
      for sym in [:lpVerb, :lpFile, :lpParameters, :lpDirectory, :lpIDList, :lpClass]
        if args[sym]
          args[sym] = "#{args[sym]}\0" unless args[sym][-1, 1] == "\0"
          struct[struct_index[sym]] = Fiddle::Pointer.to_ptr(args[sym]).to_i
        end
      end
      for sym in [:fMask, :hwnd, :nShow, :hkeyClass, :dwHotKey, :hIcon, :hMonitor, :hProcess]
        if args[sym]
          struct[struct_index[sym]] = args[sym]
        end
      end
      struct = struct.pack('LLLLLLLLLLLLLLL')
      r = Shell32.ShellExecuteEx(struct)
      struct = struct.unpack('LLLLLLLLLLLLLLL')
      return :return => r, :hProcess => struct[struct_index[:hProcess]], :hInstApp => struct[struct_index[:hInstApp]]
    end

    # Executes a file or launches an application via the shell (simpler alternative to ShellExecuteEx).
    #
    # @param args [Hash] arguments
    # @option args [Integer] :hwnd parent window handle
    # @option args [String] :lpOperation (nil) action to perform; nil defaults to "open"
    # @option args [String] :lpFile file or URL to open
    # @option args [String] :lpParameters (nil) command-line arguments
    # @option args [String] :lpDirectory (nil) working directory
    # @option args [Integer] :nShowCmd (1) window display mode
    # @return [Integer] error code; > 32 indicates success, <= 32 indicates an error
    # @api private
    def Win32.ShellExecute(args)
      args[:lpOperation] ||= 0
      args[:lpParameters] ||= 0
      args[:lpDirectory] ||= 0
      args[:nShowCmd] ||= 1
      return Shell32.ShellExecute(args[:hwnd].to_i, args[:lpOperation], args[:lpFile], args[:lpParameters], args[:lpDirectory], args[:nShowCmd])
    end

    begin
      # Additional Fiddle bindings to kernel32.dll for process enumeration.
      #
      # @api private
      module Kernel32
        extern 'int EnumProcesses(void*, int, void*)'
      end

      def Win32.EnumProcesses(args = {})
        args[:cb] ||= 400
        pProcessIds = Array.new((args[:cb] / SIZEOF_LONG), 0).pack(''.rjust((args[:cb] / SIZEOF_LONG), 'L'))
        pBytesReturned = [0].pack('L')
        r = Kernel32.EnumProcesses(pProcessIds, args[:cb], pBytesReturned)
        pBytesReturned = pBytesReturned.unpack('L')[0]
        return :return => r, :pProcessIds => pProcessIds.unpack(''.rjust((args[:cb] / SIZEOF_LONG), 'L'))[0...(pBytesReturned / SIZEOF_LONG)], :pBytesReturned => pBytesReturned
      end
    rescue
      # Fallback Fiddle bindings to psapi.dll for process enumeration on systems where kernel32 does not export it.
      #
      # @api private
      module Psapi
        extend Fiddle::Importer
        dlload 'psapi'
        extern 'int EnumProcesses(void*, int, void*)'
      end

      # Enumerates all running process identifiers via psapi.dll.
      #
      # @param args [Hash] arguments
      # @option args [Integer] :cb (400) buffer size in bytes; must be divisible by SIZEOF_LONG
      # @return [Hash] with keys: :return (Boolean success), :pProcessIds (Array<Integer> of process IDs),
      #   :pBytesReturned (Integer bytes actually written)
      # @api private
      def Win32.EnumProcesses(args = {})
        args[:cb] ||= 400
        pProcessIds = Array.new((args[:cb] / SIZEOF_LONG), 0).pack(''.rjust((args[:cb] / SIZEOF_LONG), 'L'))
        pBytesReturned = [0].pack('L')
        r = Psapi.EnumProcesses(pProcessIds, args[:cb], pBytesReturned)
        pBytesReturned = pBytesReturned.unpack('L')[0]
        return :return => r, :pProcessIds => pProcessIds.unpack(''.rjust((args[:cb] / SIZEOF_LONG), 'L'))[0...(pBytesReturned / SIZEOF_LONG)], :pBytesReturned => pBytesReturned
      end
    end

    # Checks if the Windows OS is Windows XP (major version < 6).
    #
    # @return [Boolean] true if Windows XP or earlier, false for Vista and newer
    # @api private
    def Win32.isXP?
      return (Win32.GetVersionEx[:dwMajorVersion] < 6)
    end

    #      def Win32.isWin8?
    #         r = Win32.GetVersionEx
    #         return ((r[:dwMajorVersion] == 6) and (r[:dwMinorVersion] >= 2))
    #      end
    def Win32.admin?
      if Win32.isXP?
        return true
      else
        r = Win32.OpenProcessToken(:ProcessHandle => Win32.GetCurrentProcess, :DesiredAccess => TOKEN_QUERY)
        token_handle = r[:TokenHandle]
        r = Win32.GetTokenInformation(:TokenInformationClass => TokenElevation, :TokenHandle => token_handle)
        return (r[:TokenIsElevated] != 0)
      end
    end
  end
end

## End of TODO

begin
  require 'sqlite3'
rescue LoadError => sqlite_load_error
  # --bypass-gemcheck: report the load failure as it is, without a repair.
  raise if Lich::GemCheck.bypass_requested?

  # sqlite3 is a required dependency. It is restored only from an approved,
  # hash-verified Ruby4Lich5 manifest unit; this never falls back to `gem
  # install` or a user GEM_HOME.
  unless Lich::GemCheck.self_healing_supported?
    Lich::GemCheck.alert(missing: ['sqlite3'], groups: [:default], error: sqlite_load_error)
    exit 1
  end

  result = Lich::GemCheck.recover_with_consent!(['sqlite3'], force: true, groups: [:default])
  if result.nil?
    exit 1
  elsif result.restart_required
    Lich::GemCheck.exit_after_scheduled_repair!
  elsif result.success?
    begin
      require 'sqlite3'
    rescue LoadError => e
      Lich::GemCheck.alert(missing: ['sqlite3'], groups: [:default], error: e)
      exit 1
    end
  else
    Lich::GemCheck.alert(
      missing: ['sqlite3'], groups: [:default], error: Lich::GemCheck.recovery_error(result)
    )
    exit 1
  end
end

unless ARGV.any? { |arg| arg.match?(/^--no-(?:gtk|gui)$/i) }
  begin
    require 'gtk3'
    HAVE_GTK = true
  rescue LoadError => gtk_load_error
    # --bypass-gemcheck: report the load failure as it is, without a repair.
    raise if Lich::GemCheck.bypass_requested?

    # gtk3 stands for the whole GTK runtime unit in the manifest. A missing
    # native dependency therefore restores the complete, ordered closure.
    if Lich::GemCheck.self_healing_supported?
      result = Lich::GemCheck.recover_with_consent!(['gtk3'], force: true, groups: [:gtk])
      if result.nil?
        exit 1
      elsif result.restart_required
        Lich::GemCheck.exit_after_scheduled_repair!
      elsif result.success?
        begin
          require 'gtk3'
          HAVE_GTK = true
        rescue LoadError => recovered_error
          Lich::GemCheck.alert(missing: ['gtk3'], groups: [:gtk], error: recovered_error)
          exit 1
        end
      else
        Lich::GemCheck.alert(
          missing: ['gtk3'], groups: [:gtk], error: Lich::GemCheck.recovery_error(result)
        )
        exit 1
      end
    else
      # GTK is required unless the user explicitly selected a headless launch.
      # Do not infer that choice from DISPLAY, TTY, or cron environment state.
      Lich::GemCheck.alert(missing: ['gtk3'], groups: [:gtk], error: gtk_load_error)
      exit 1
    end
  end
else
  HAVE_GTK = false
  @early_gtk_error = 'info: GTK disabled by command-line option'
end

unless File.exist?(LICH_DIR)
  begin
    Dir.mkdir(LICH_DIR)
  rescue
    message = "An error occured while attempting to create directory #{LICH_DIR}\n\n"
    if not File.exist?(LICH_DIR.sub(/[\\\/]$/, '').slice(/^.+[\\\/]/).chop)
      message.concat "This was likely because the parent directory (#{LICH_DIR.sub(/[\\\/]$/, '').slice(/^.+[\\\/]/).chop}) doesn't exist."
    elsif defined?(Win32) and (Win32.GetVersionEx[:dwMajorVersion] >= 6) and (LICH_DIR !~ /^[A-Za-z]:[\\\/](Users|Documents and Settings)(?:[\\\/]|$)/i)
      message.concat "This was likely because Lich doesn't have permission to create files and folders here.  It is recommended to put Lich in your Documents folder."
    else
      message.concat $!.to_s
    end
    Lich.msgbox(:message => message, :icon => :error)
    exit
  end
end

Dir.chdir(LICH_DIR)

unless File.exist?(TEMP_DIR)
  begin
    Dir.mkdir(TEMP_DIR)
  rescue
    message = "An error occured while attempting to create directory #{TEMP_DIR}\n\n"
    if not File.exist?(TEMP_DIR.sub(/[\\\/]$/, '').slice(/^.+[\\\/]/).chop)
      message.concat "This was likely because the parent directory (#{TEMP_DIR.sub(/[\\\/]$/, '').slice(/^.+[\\\/]/).chop}) doesn't exist."
    elsif defined?(Win32) and (Win32.GetVersionEx[:dwMajorVersion] >= 6) and (TEMP_DIR !~ /^[A-Za-z]:[\\\/](Users|Documents and Settings)(?:[\\\/]|$)/i)
      message.concat "This was likely because Lich doesn't have permission to create files and folders here.  It is recommended to put Lich in your Documents folder."
    else
      message.concat $!.to_s
    end
    Lich.msgbox(:message => message, :icon => :error)
    exit
  end
end

begin
  debug_filename = "#{TEMP_DIR}/debug-#{Time.now.strftime("%Y-%m-%d-%H-%M-%S-%L")}.log"
  $stderr = File.open(debug_filename, 'w')
rescue
  message = "An error occured while attempting to create file #{debug_filename}\n\n"
  if defined?(Win32) and (TEMP_DIR !~ /^[A-Za-z]:[\\\/](Users|Documents and Settings)(?:[\\\/]|$)/i) and not Win32.isXP?
    message.concat "This was likely because Lich doesn't have permission to create files and folders here.  It is recommended to put Lich in your Documents folder."
  else
    message.concat $!.to_s
  end
  Lich.msgbox(:message => message, :icon => :error)
  exit
end

$stderr.sync = true
Lich.log "info: Lich #{LICH_VERSION}"
Lich.log "info: Branch - #{LICH_BRANCH}" if defined?(LICH_BRANCH)
Lich.log "info: Repo - #{LICH_BRANCH_REPO}" if defined?(LICH_BRANCH_REPO)
Lich.log "info: Ruby #{RUBY_VERSION}"
Lich.log "info: #{RUBY_PLATFORM}"
Lich.log @early_gtk_error if @early_gtk_error
@early_gtk_error = nil
# GemCheck ran before this log existed; record what it noted on a start
# that continued.
Lich::GemCheck.flush_startup_notes { |message| Lich.log(message) }

unless File.exist?(DATA_DIR)
  begin
    Dir.mkdir(DATA_DIR)
  rescue
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
    Lich.msgbox(:message => "An error occured while attempting to create directory #{DATA_DIR}\n\n#{$!}", :icon => :error)
    exit
  end
end
unless File.exist?(SCRIPT_DIR)
  begin
    Dir.mkdir(SCRIPT_DIR)
  rescue
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
    Lich.msgbox(:message => "An error occured while attempting to create directory #{SCRIPT_DIR}\n\n#{$!}", :icon => :error)
    exit
  end
end
unless File.exist?("#{SCRIPT_DIR}/custom")
  begin
    Dir.mkdir("#{SCRIPT_DIR}/custom")
  rescue
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
    Lich.msgbox(:message => "An error occured while attempting to create directory #{SCRIPT_DIR}/custom\n\n#{$!}", :icon => :error)
    exit
  end
end
unless File.exist?(MAP_DIR)
  begin
    Dir.mkdir(MAP_DIR)
  rescue
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
    Lich.msgbox(:message => "An error occured while attempting to create directory #{MAP_DIR}\n\n#{$!}", :icon => :error)
    exit
  end
end
unless File.exist?(LOG_DIR)
  begin
    Dir.mkdir(LOG_DIR)
  rescue
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
    Lich.msgbox(:message => "An error occured while attempting to create directory #{LOG_DIR}\n\n#{$!}", :icon => :error)
    exit
  end
end
unless File.exist?(BACKUP_DIR)
  begin
    Dir.mkdir(BACKUP_DIR)
  rescue
    Lich.log "error: #{$!}\n\t#{$!.backtrace.join("\n\t")}"
    Lich.msgbox(:message => "An error occured while attempting to create directory #{BACKUP_DIR}\n\n#{$!}", :icon => :error)
    exit
  end
end

Lich.init_db

Lich.cleanup_debug_logs(TEMP_DIR)

# todo: deprecate / remove for Ruby 3.2.1?
if (RUBY_VERSION =~ /^2\.[012]\./)
  begin
    did_trusted_defaults = Lich.db.get_first_value("SELECT value FROM lich_settings WHERE name='did_trusted_defaults';")
  rescue SQLite3::BusyException
    sleep 0.1
    retry
  end
  if did_trusted_defaults.nil?
    Script.trust('repository')
    Script.trust('lnet')
    Script.trust('narost')
    begin
      Lich.db.execute("INSERT INTO lich_settings(name,value) VALUES('did_trusted_defaults', 'yes');")
    rescue SQLite3::BusyException
      sleep 0.1
      retry
    end
  end
end

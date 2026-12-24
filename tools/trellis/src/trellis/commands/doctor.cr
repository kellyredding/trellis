module Trellis
  module Commands
    # `trellis doctor`: ReleaseKit's check of the install first, then Trellis's
    # own checks of what isn't the install's, all reported rather than stopping
    # at the first. The app being down is reported, never a failure on its own.
    module Doctor
      extend self

      # The word ReleaseKit's forwarder calls Trellis back with, then its
      # check's status; left out of the help, as no one types it.
      ENTRY = "doctor-own-checks"

      HELP = <<-TEXT
        trellis doctor — check the install, the config and the app

        First the install: its record, trellis and Trellis.app against that
        record, their signer, and the copies of Trellis.app Launch Services
        knows (`trellis update --doctor` checks this alone).

        Then the config path, where its symlink resolves, whether it is a file
        or the built-in starter, and whether it is valid; and whether the app
        answers, its version, its Accessibility grant and whether its last
        config reload worked.

        Exits 1 when a check is off. The app not running, or keeping its last
        good config after a failed reload, is a warning. For JSON, ask
        `trellis status --json` and `trellis config validate --json`.
        TEXT

      enum Level
        Ok
        Warn
        Off
      end

      record Check, level : Level, text : String

      def run(argv : Array(String)) : Int32
        args = Args.parse(argv)
        Support.help(args, HELP).try { |code| return code }
        args.at_most(0)
        if args.json?
          raise UsageError.new("doctor has no --json output; use `trellis status --json` and `trellis config validate --json`")
        end
        Update.doctor
      end

      # Run once ReleaseKit's check has ended, given its status, which stands
      # when it isn't 0.
      def own_checks(status : Int32) : Int32
        checks = config_checks + app_checks
        STDOUT.puts
        checks.each { |check| STDOUT.puts "#{check.level.to_s.downcase.ljust(4)} #{tilde(check.text)}" }
        return status unless status.zero?
        checks.any?(&.level.off?) ? ExitCode::FAILED : ExitCode::OK
      end

      # Whole paths only, as in ReleaseKit's `said`: a folder whose name starts
      # like HOME's isn't HOME, nor is a backup's copy of it.
      private def tilde(text : String) : String
        home = ENV["HOME"]?.try(&.rstrip('/'))
        return text unless home && home.starts_with?('/')
        homes = [home]
        homes << File.realpath(home) if File.directory?(home)
        paths = (homes.uniq - ["/"]).sort_by { |path| -path.size }.join('|') { |path| Regex.escape(path) }
        text.gsub(/(?<![\p{L}\p{M}\p{N}._~\/)-])(?:#{paths})(?=\/|$|[\n,;:)'"])/, "~")
      end

      private def config_checks : Array(Check)
        path = Paths.config_file
        loaded = Config::Store.load(path)
        resolved = loaded.resolved_path
        detail = "the config is at #{path}"
        detail += " -> #{resolved}" if resolved && resolved != path.expand
        detail += " (missing: using the built-in starter)" if loaded.source.starter?
        checks = [Check.new(Level::Ok, detail)]

        result = loaded.validate
        if model = result.model
          checks << Check.new(Level::Ok, "the config is valid: #{model.placements.size} placements, #{model.bindings.size} bindings")
        else
          checks << Check.new(Level::Off, "the config is invalid: #{result.errors.join("; ")}")
        end
        checks.concat(result.warnings.map { |warning| Check.new(Level::Warn, "the config: #{warning}") })
      rescue error : InvalidConfig
        [Check.new(Level::Off, "the config at #{Paths.config_file} is invalid: #{error.errors.join("; ")}")]
      rescue error : Error
        [Check.new(Level::Off, error.message || "the config at #{Paths.config_file} can't be read")]
      end

      private def app_checks : Array(Check)
        status = SocketClient.request("status")
        checks = [] of Check
        version = status["version"]?.try(&.as_s?)
        if version == VERSION
          checks << Check.new(Level::Ok, "Trellis.app is running, version #{version}")
        else
          checks << Check.new(Level::Warn, "Trellis.app is running, version #{version || "unknown"}, and this CLI is #{VERSION}: restart Trellis")
        end

        if status["accessibility"]?.try(&.as_bool?)
          checks << Check.new(Level::Ok, "Accessibility is granted")
        else
          checks << Check.new(Level::Off, "Accessibility is not granted: System Settings > Privacy & Security > Accessibility")
        end

        app_config = status["config"]?
        if app_config && app_config["loaded"]?.try(&.as_bool?)
          if error = app_config["error"]?.try(&.as_s?)
            checks << Check.new(Level::Warn,
              "Trellis.app is keeping the last good config; the last reload failed: #{error.lines.map(&.strip).reject(&.empty?).join("; ")}")
          else
            checks << Check.new(Level::Ok, "Trellis.app has loaded the config")
          end
        else
          checks << Check.new(Level::Warn, "Trellis.app's config: #{app_config.try { |config| Format.app_config(config) } || "not reported"}")
        end
        checks
      rescue SocketClient::NotRunning
        [Check.new(Level::Warn, "Trellis.app is not running")]
      rescue failure : Error
        [Check.new(Level::Off, "Trellis.app: #{failure.message || "did not answer"}")]
      end
    end
  end
end

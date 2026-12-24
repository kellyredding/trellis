module Trellis
  module Commands
    # `trellis update` and `trellis doctor` exec ReleaseKit's forwarder through
    # /bin/bash (its README, "A program in another language"), which runs the
    # releasekit-update beside this program.
    module Update
      extend self

      FORWARDER = {{ read_file("#{__DIR__}/../../../../../vendor/ReleaseKit/scripts/update-forward.sh") }}

      # ReleaseKit's line for a /bin/bash that won't start: a printf format, one
      # %s for the app's name, ending in its own newline.
      NO_BASH = {{ read_file("#{__DIR__}/../../../../../vendor/ReleaseKit/scripts/update-forward-no-bash.txt") }}

      # The words are the helper's, passed on unread.
      def run(words : Array(String)) : Int32
        hand_over(["update", "Trellis", program] + words)
      end

      # Once the helper's doctor has ended, bash execs this program again with
      # Doctor::ENTRY and the helper's status; given --json, it runs that as a
      # child and prints both parts as JSON.
      def doctor(words : Array(String)) : Int32
        hand_over(["doctor", "--own-checks", Doctor::ENTRY, "Trellis", program] + words)
      end

      private def program : String
        Process.executable_path.not_nil!
      end

      # Returns only when bash itself can't start.
      private def hand_over(words : Array(String)) : Int32
        # Crystal ignores SIGPIPE as it starts and exec keeps that; bash can't
        # set it back, so the helper and its installer would err, not end.
        Signal::PIPE.reset
        Process.exec("/bin/bash", ["-c", FORWARDER, "releasekit-forward"] + words)
      rescue IO::Error # File::Error is one
        STDERR.print NO_BASH % "Trellis"
        ExitCode::FAILED
      end
    end
  end
end

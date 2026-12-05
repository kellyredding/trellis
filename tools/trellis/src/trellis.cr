require "json"
require "socket"

# Explicit and first: the glob below loads alphabetically, and every error
# class needs its superclass defined before it.
require "./trellis/error"
require "./trellis/**"

module Trellis
  VERSION        = {{ read_file("#{__DIR__}/../../../VERSION").strip }}
  STARTER_CONFIG = {{ read_file("#{__DIR__}/../../../config/starter.json") }}
end

# Specs require this file to reach the library without running the program;
# integration specs run the built binary instead.
unless ENV.has_key?("TRELLIS_SKIP_CLI")
  # Crystal makes an inherited stdin pipe non-blocking, and the flag is shared:
  # a shell `while read` loop calling this would then fail its next read.
  IO::FileDescriptor.set_blocking(STDIN.fd, true)
  Trellis::CLI.run(ARGV)
end

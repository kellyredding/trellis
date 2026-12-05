require "spec"
require "file_utils"
require "digest/sha256"

# Reach the library without running the program. Integration examples run
# the built binary instead: exit codes and streams are only observable from
# outside the process.
ENV["TRELLIS_SKIP_CLI"] = "1"

require "../src/trellis"

module SpecHelper
  extend self

  BINARY   = File.expand_path("../build/trellis", __DIR__)
  FIXTURES = Path.new(File.expand_path("../../../fixtures", __DIR__))

  record Result, stdout : String, stderr : String, exit_code : Int32 do
    def json : JSON::Any
      JSON.parse(stdout)
    end
  end

  # One example's world: a private TRELLIS_ROOT whose socket nothing listens
  # on, so config writes never reach a real app.
  class Sandbox
    getter root : Path

    def initialize(@root : Path)
    end

    def config : Path
      @root / "config.json"
    end

    def write_config(body : String) : Nil
      File.write(config.to_s, body)
    end

    def read_config : String
      File.read(config.to_s)
    end

    def env : Hash(String, String?)
      {
        "TRELLIS_ROOT"        => @root.to_s,
        "TRELLIS_CONFIG"      => nil,
        "TRELLIS_RUNTIME_DIR" => nil,
        "TRELLIS_SOCKET"      => nil,
        "TRELLIS_BINARY"      => nil,
        "TRELLIS_SKIP_CLI"    => nil,
        # A missing lsregister, unless an example writes a fake there.
        "TRELLIS_APPLICATIONS_DIR" => applications.to_s,
        "TRELLIS_LSREGISTER"       => lsregister.to_s,
      } of String => String?
    end

    def applications : Path
      @root / "Applications"
    end

    def lsregister : Path
      @root / "lsregister"
    end

    # An installed Trellis.app as install.sh leaves one, unsigned, with the
    # given build commit stamped into its Info.plist (none when nil).
    def install_app(commit : String?, version : String = "0.1.0") : Path
      app = applications / "Trellis.app"
      Dir.mkdir_p(app / "Contents")
      stamp = commit ? "<key>TrellisBuildCommit</key><string>#{commit}</string>" : ""
      File.write(app / "Contents" / "Info.plist", <<-PLIST)
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>CFBundleShortVersionString</key><string>#{version}</string>#{stamp}
        </dict></plist>
        PLIST
      app
    end

    # The installed CLI as a plain file, returning its SHA-256.
    def install_cli(body : String = "trellis") : String
      path = @root / "bin" / "trellis"
      Dir.mkdir_p(path.parent)
      File.write(path, body)
      Digest::SHA256.hexdigest(body)
    end

    def write_manifest(commit : String = "abc123def456", sha256 : String = "00", signer : String = "Trellis Release Signing") : Nil
      File.write(@root / "installed-manifest.json", <<-JSON)
        {
          "version": "0.1.0",
          "commit": "#{commit}",
          "dirty": false,
          "built_at": "2026-11-24T10:00:00Z",
          "signing": "op",
          "signer": "#{signer}",
          "trellis_sha256": "#{sha256}"
        }
        JSON
    end
  end

  def sandbox(&)
    dir = File.tempname("trellis-spec")
    Dir.mkdir_p(dir)
    real = Path.new(File.realpath(dir))
    begin
      yield Sandbox.new(real)
    ensure
      FileUtils.rm_rf(real.to_s)
    end
  end

  def run(sandbox : Sandbox, args : Array(String),
          extra_env : Hash(String, String?) = {} of String => String?,
          chdir : String? = nil) : Result
    unless File::Info.executable?(BINARY)
      raise "trellis is not built at #{BINARY}; run `make dev` first"
    end
    stdout = IO::Memory.new
    stderr = IO::Memory.new
    status = Process.run(BINARY, args, env: sandbox.env.merge(extra_env),
      output: stdout, error: stderr, chdir: chdir)
    Result.new(stdout.to_s, stderr.to_s, status.exit_code? || 128 + (status.exit_signal?.try(&.value) || 0))
  end

  # Runs the binary once per line of a `while read` loop that hands it the
  # loop's stdin, as an agent's script does, returning what the loop printed.
  # Each line is written only after the binary has run for the one before, so
  # the loop's next read always meets an empty pipe, however long it takes.
  def run_in_read_loop(sandbox : Sandbox, args : Array(String)) : Result
    unless File::Info.executable?(BINARY)
      raise "trellis is not built at #{BINARY}; run `make dev` first"
    end
    script = <<-SH
      ran=$(mktemp -d)
      for line in one two three; do
        echo "$line"
        for _ in $(seq 100); do [ -e "$ran/$line" ] && break; sleep 0.05; done
        sleep 0.2
      done |
        while IFS= read -r line; do
          echo "got $line"; "$BIN" "$@" > /dev/null; touch "$ran/$line"
        done
      rm -rf "${ran:?}"
      SH
    stdout = IO::Memory.new
    stderr = IO::Memory.new
    status = Process.run("/bin/bash", ["-c", script, "bash"] + args,
      env: sandbox.env.merge({"BIN" => BINARY} of String => String?), output: stdout, error: stderr)
    Result.new(stdout.to_s, stderr.to_s, status.exit_code? || 128 + (status.exit_signal?.try(&.value) || 0))
  end

  # A stand-in for the app: answers each request with the reply line given
  # for its event (closing without a reply for any other event), and records
  # the requests. The socket is bound by a path relative to the sandbox, which
  # the CLI is run from, because temporary directories here can exceed the
  # 104-byte socket path limit.
  class FakeApp
    SOCKET = "app.sock"

    getter requests = [] of JSON::Any
    @server : UNIXServer

    def initialize(@dir : Path, @replies : Hash(String, String))
      @server = Dir.cd(@dir.to_s) { UNIXServer.new(SOCKET) }
      spawn { serve }
    end

    def request : JSON::Any
      requests.size.should eq(1)
      requests.first
    end

    def env : Hash(String, String?)
      {"TRELLIS_SOCKET" => SOCKET} of String => String?
    end

    def close : Nil
      @server.close rescue nil
      File.delete?((@dir / SOCKET).to_s)
    end

    private def serve : Nil
      while client = (@server.accept? rescue nil)
        begin
          line = client.gets
          next unless line
          request = JSON.parse(line)
          @requests << request
          if reply = @replies[request["event"].as_s]?
            client << reply << '\n'
          end
        rescue IO::Error
        ensure
          client.close rescue nil
        end
      end
    end
  end

  def with_app(sandbox : Sandbox, replies : Hash(String, String), &)
    app = FakeApp.new(sandbox.root, replies)
    begin
      yield app
    ensure
      app.close
    end
  end

  def run_live(sandbox : Sandbox, app : FakeApp, args : Array(String)) : Result
    run(sandbox, args, app.env, chdir: sandbox.root.to_s)
  end

  def write_executable(path : Path, body : String) : Path
    Dir.mkdir_p(path.parent)
    File.write(path, body)
    File.chmod(path, 0o755)
    path
  end

  # A git repository shaped like a Trellis checkout, whose bin/package and
  # install.sh are the given stand-ins, so `update --local` never signs or
  # installs anything. With `trellis: false` it lacks TrellisApp/project.yml.
  def checkout(sandbox : Sandbox, package : String = "#!/bin/sh\n", install : String = "#!/bin/sh\n",
               trellis : Bool = true) : Path
    root = sandbox.root / "checkout"
    Dir.mkdir_p(root / "tools")
    Process.run("git", ["init", "-q", root.to_s]).success?.should be_true
    write_executable(root / "bin" / "package", package)
    write_executable(root / "install.sh", install)
    if trellis
      Dir.mkdir_p(root / "TrellisApp")
      File.write(root / "TrellisApp" / "project.yml", "name: Trellis\n")
    end
    root
  end

  # JSON values with every number as a Float64, so `0` equals `0.0`.
  def normalize(value : JSON::Any) : JSON::Any
    case raw = value.raw
    when Int64 then JSON::Any.new(raw.to_f)
    when Array then JSON::Any.new(raw.map { |item| normalize(item) })
    when Hash  then JSON::Any.new(raw.transform_values { |item| normalize(item) })
    else            value
    end
  end

  def validate(json : String) : Trellis::Config::Result
    tree = Trellis::Config::Reader.parse(json)
    Trellis::Config::Validator.validate(tree, Trellis::Config::Source::File, Path.new("config.json"))
  end

  def errors(json : String) : Array(String)
    validate(json).errors
  end
end

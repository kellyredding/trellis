require "../spec_helper"

private REPO  = File.expand_path("../../../..", __DIR__)
private AUDIT = File.join(REPO, "scripts/check-disclosure.sh")

# Made up, and joined here so the audit does not refuse this file.
private STRANGER = "stranger@" + "madeup.invalid"

# Changes the throwaway world before the audit runs, returning what to add to
# its environment.
private alias Setup = Path -> Hash(String, String?)

private AS_IS = Setup.new { {} of String => String? }

# Runs the audit over a throwaway repository holding one file, with a denylist
# of one word, zebrafish. HOME is the sandbox, so no run reaches a real list.
private def audit(notes : String, args : Array(String) = [] of String, path : String? = ENV["PATH"]?,
                  name : String = "notes.txt", terms : String? = "zebrafish\n",
                  setup : Setup = AS_IS) : SpecHelper::Result
  SpecHelper.sandbox do |sandbox|
    repo = sandbox.root / "repo"
    SpecHelper.write_executable(repo / "scripts" / "check-disclosure.sh", File.read(AUDIT))
    Dir.mkdir_p((repo / name).parent)
    File.write((repo / name).to_s, notes)
    File.write((sandbox.root / "denylist.txt").to_s, terms) if terms
    Process.run("git", ["init", "-q", repo.to_s]).success?.should be_true
    Process.run("git", ["-C", repo.to_s, "add", "-A"]).success?.should be_true

    stdout = IO::Memory.new
    stderr = IO::Memory.new
    env = {
      "PATH"                      => path,
      "HOME"                      => sandbox.root.to_s,
      "TRELLIS_DENYLIST"          => (sandbox.root / "denylist.txt").to_s,
      "TRELLIS_ALLOW_NO_DENYLIST" => nil,
      "RIPGREP_CONFIG_PATH"       => nil,
    } of String => String?
    status = Process.run((repo / "scripts" / "check-disclosure.sh").to_s, args,
      env: env.merge(setup.call(sandbox.root)), output: stdout, error: stderr, chdir: repo.to_s)
    SpecHelper::Result.new(stdout.to_s, stderr.to_s, status.exit_code? || 1)
  end
end

private def with_env(env : Hash(String, String?)) : Setup
  Setup.new { env }
end

# The lines of ReleaseKit's vendored files that have the shape of a leak and are
# none, joined here so this file does not lean on the audit's allowances.
private EXCUSED = [
  "rkkn_base=\"op://" + "$rkkn_vault_id/$rkkn_id\"",
  "echo \"  1. In your shell profile: export $RK_KEYSTORE_ITEM_VAR='op://" + "$rkkn_vault_name/$rkkn_title'\"",
  "    echo \"  1. In your shell profile: export $RK_SIGNING_OP_ITEM_VAR='op://" + "$rksi_vault/$rksi_title'\"",
  "8KiVflxA3HzaEsnmKcWnsnIaLaewdUbT5BaV+30019N8PE2rg+agIqPP72ciiDI" + "ufa8k2Vtaklxs",
  "35ps3VFspWUdm" + "8P1VtdHx7JFe0/fPlLT8awmdh6tM8hbKRlHiFonr02tvDjHLHqNDHhGAl1b9Ai/",
]

# The kinds of finding a report names, each with the lines it names.
private def findings(stdout : String) : Hash(String, Array(Int32))
  found = {} of String => Array(Int32)
  kind = ""
  stdout.each_line do |line|
    if match = line.match(/^    .+:(\d+)$/)
      (found[kind] ||= [] of Int32) << match[1].to_i
    elsif line.starts_with?("  ")
      kind = line.strip
    end
  end
  found.transform_values(&.sort)
end

describe "the disclosure audit" do
  it "says clean when it searched and found nothing" do
    result = audit("mail someone@example.com\n")
    result.exit_code.should eq(0)
    result.stdout.should contain("  clean\n")
  end

  it "refuses without ripgrep rather than say clean" do
    result = audit("a zebrafish\n", path: "/usr/bin:/bin")
    result.exit_code.should eq(2)
    result.stderr.should contain("ripgrep (rg) is not installed")
    result.stdout.should_not contain("clean")
  end

  it "finds a real address beside a placeholder, and prints neither" do
    result = audit("from someone@example.com to #{STRANGER}\n")
    result.exit_code.should eq(1)
    result.stdout.should contain("    notes.txt:1\n")
    result.stdout.should_not contain("@")
  end

  it "prints where a denylisted term is, never the line, whatever the file's name" do
    result = audit("fine\na Zebrafish\n", name: "odd:name.txt")
    result.exit_code.should eq(1)
    result.stdout.should contain("  denylisted term (denylist line 1)\n    odd:name.txt:2\n")
    result.stdout.downcase.should_not contain("zebrafish")
  end

  it "does not repeat an argument that is not a file" do
    result = audit("fine\n", ["--file", "a zebrafish"])
    result.exit_code.should eq(2)
    result.stderr.should eq("check-disclosure.sh: --file path 1 is not a file\n")
  end

  it "audits the files --file names, tracked or not" do
    draft = Setup.new do |root|
      File.write((root / "repo" / "draft.txt").to_s, "a zebrafish\n")
      {} of String => String?
    end
    result = audit("fine\n", ["--file", "draft.txt"], setup: draft)
    result.exit_code.should eq(1)
    result.stdout.should contain("/repo/draft.txt:1\n")
  end

  it "refuses when a tracked file can't be read" do
    unreadable = Setup.new do |root|
      File.chmod((root / "repo" / "notes.txt").to_s, 0o000)
      {} of String => String?
    end
    result = audit("a zebrafish\n", setup: unreadable)
    result.exit_code.should eq(2)
    result.stderr.should contain("failed, so nothing is proved clean")
    result.stdout.should_not contain("clean")
  end

  it "searches the same whatever ripgrep's own config says" do
    {"--max-count=0" => "zebrafish\n", "--no-such-flag" => "zebra.+fish\n"}.each do |flag, terms|
      config = Setup.new do |root|
        File.write((root / "ripgreprc").to_s, "#{flag}\n")
        {"RIPGREP_CONFIG_PATH" => (root / "ripgreprc").to_s} of String => String?
      end
      result = audit("a zebra-fish, a zebrafish\n", terms: terms, setup: config)
      result.exit_code.should eq(1), flag
      result.stdout.should contain("    notes.txt:1\n")
    end
  end

  it "looks for a term as written and as a regular expression" do
    result = audit("an a(b\na zebra--fish\nthe x+y\n", terms: "a\\(b\nzebra.+fish\nx+y\n")
    result.exit_code.should eq(1)
    result.stdout.should contain("  denylisted term (denylist line 1)\n    notes.txt:1\n")
    result.stdout.should contain("  denylisted term (denylist line 2)\n    notes.txt:2\n")
    result.stdout.should contain("  denylisted term (denylist line 3)\n    notes.txt:3\n")
    result.stdout.should_not contain("zebra")
  end

  it "refuses a term that is no regular expression" do
    result = audit("a zebra(fish\n", terms: "zebra(fish\n")
    result.exit_code.should eq(2)
    result.stderr.should eq("check-disclosure.sh: a line of the denylist is not a valid regular expression, " \
                            "so nothing is proved clean. Put a backslash before a character meant as itself.\n")
    # The message itself says "proved clean", so only stdout can be free of it.
    result.stdout.should_not contain("clean")
    result.stdout.should_not contain("zebra")
  end

  it "refuses when the trial of a term as a regular expression is killed" do
    # Stands in for rg: dies on the trial, the only quiet run, else is rg.
    killed = Setup.new do |root|
      real = Process.find_executable("rg").not_nil!
      SpecHelper.write_executable(root / "bin" / "rg", <<-SH)
        #!/bin/sh
        case " $* " in *" --quiet "*) kill -TERM $$ ;; esac
        exec '#{real}' "$@"
        SH
      {"PATH" => "#{root / "bin"}:#{ENV["PATH"]}"} of String => String?
    end
    result = audit("fine\n", terms: "zebra.+fish\n", setup: killed)
    result.exit_code.should eq(2)
    result.stderr.should contain("the search for \"denylisted term (denylist line 1)\" failed")
    result.stdout.should_not contain("clean")
  end

  it "refuses a missing or empty list, unless told there is none" do
    missing = audit("fine\n", terms: nil)
    missing.exit_code.should eq(1)
    missing.stdout.should contain("FAILED: no denylist at $TRELLIS_DENYLIST.\n")
    missing.stdout.should_not contain("clean")

    empty = audit("fine\n", terms: "# no terms\n\n")
    empty.exit_code.should eq(1)
    empty.stdout.should contain("FAILED: the denylist at $TRELLIS_DENYLIST has no terms.\n")
    empty.stdout.should_not contain("clean")

    allowed = audit("fine\n", terms: nil, setup: with_env({"TRELLIS_ALLOW_NO_DENYLIST" => "1"} of String => String?))
    allowed.exit_code.should eq(0)
    allowed.stdout.should contain("proceeding on TRELLIS_ALLOW_NO_DENYLIST\n")
    allowed.stdout.should contain("  clean\n")
  end

  it "reads ~/.trellis/denylist.txt when TRELLIS_DENYLIST names no other" do
    at_home = Setup.new do |root|
      Dir.mkdir_p(root / ".trellis")
      File.write((root / ".trellis" / "denylist.txt").to_s, "walrus\n")
      {"TRELLIS_DENYLIST" => nil} of String => String?
    end
    result = audit("a walrus\n", setup: at_home)
    result.exit_code.should eq(1)
    result.stdout.should contain("  denylisted term (denylist line 1)\n    notes.txt:1\n")
    result.stdout.should contain("  denylist: ~/.trellis/denylist.txt (1 terms)\n")
  end

  it "refuses a list it can't read, naming the variable and not the path" do
    unreadable = Setup.new do |root|
      File.chmod((root / "denylist.txt").to_s, 0o000)
      {} of String => String?
    end
    result = audit("fine\n", setup: unreadable)
    result.exit_code.should eq(2)
    result.stderr.should eq("check-disclosure.sh: could not read the denylist, $TRELLIS_DENYLIST\n")
    result.stdout.should_not contain("clean")
  end

  it "keeps its allowances" do
    allowed = <<-JSON
      someone@example.com someone@mail.example.org someone@example.net icon_16x16@2x.png
      op://V/I op://<vault>/<item> op://…/x op://Vault/x op://Example Vault/x
      op://Work/x op://Personal/x op://[^/]+/x
      example.1password.com <account>.1password.eu
      ABCDEFGHIJKLMNOPQRSTUVWXYZ 12345678901234567890123456
      /Users/me /Users/you /Users/someone /Users/Shared /Users/<name>
      "https://example.com" "https://app.test" "*.api.example.org" "example.1password.com"
      "com.kellyredding.trellis" "com.kellyredding.trellis.smoke"
      JSON
    result = audit(allowed, name: "fixtures/allowed.json")
    result.stdout.should contain("  clean\n")
    result.exit_code.should eq(0)
  end

  it "names the kind and line of each structural leak, never the text" do
    leaks = [
      STRANGER,
      "op://" + "zed household/item",
      "zedfish." + "1password.com",
      "a1b2c3d4e5f6g" + "7h8i9j0k1l2m3",
      "/Users/" + "zed/notes",
      %("https://zedfish.io"),
      %("com.kellyredding.) + %(zedfish"),
    ]
    result = audit(leaks.join('\n'), name: "fixtures/leaks.json")
    result.exit_code.should eq(1)
    {
      "email address not on example.com, .org or .net"           => [1],
      "1Password reference to a vault that is not a placeholder" => [2],
      "1Password account address that is not a placeholder"      => [3],
      "26-character 1Password-style ID"                          => [4],
      "personal path under /Users"                               => [5],
      "host on a real domain in a fixture or the starter config" => [6, 7],
    }.each do |kind, lines|
      found = lines.join { |line| "    fixtures/leaks.json:#{line}\n" }
      result.stdout.should contain("  #{kind}\n#{found}")
    end
    result.stdout.should_not contain("zed")
  end

  it "passes each excused line of the vendored files" do
    result = audit(EXCUSED.join('\n'))
    result.stdout.should contain("  clean\n")
    result.exit_code.should eq(0)
  end

  it "finds a private detail beside an excused line" do
    beside = {
      "email address not on example.com, .org or .net"           => STRANGER,
      "1Password reference to a vault that is not a placeholder" => "op://" + "zed household/item",
      "1Password account address that is not a placeholder"      => "zedfish." + "1password.com",
      "26-character 1Password-style ID"                          => "a1b2c3d4e5f6g" + "7h8i9j0k1l2m3",
      "personal path under /Users"                               => "/Users/" + "zed/notes",
      "denylisted term (denylist line 1)"                        => "zebrafish",
    }
    lines = [] of String
    expected = {} of String => Array(Int32)
    beside.each do |kind, detail|
      EXCUSED.each do |line|
        lines << "#{line} #{detail}"
        (expected[kind] ||= [] of Int32) << lines.size
      end
    end
    result = audit(lines.join('\n'))
    result.exit_code.should eq(1)
    findings(result.stdout).should eq(expected)
  end

  it "finds the excused text once it is a little changed" do
    references = [
      "$rkkn_vault", "$rkkn_vault_ids", "$rksi_vault_id", "$RKSI_VAULT", "${rksi_vault}",
      "rksi_vault", "$rksi_vault zed",
    ].map { |vault| "op://" + "#{vault}/item" }
    pieces = [
      "agIqPP72ciiDI" + "ufa8k2Vtaklxz", "agIqPP72ciiDI" + "ufa8k2VtaklxS",
      "35ps3VFspWUdm" + "8P1VtdHx7JFe1", "35ps3VFspWUdm" + "8P1VtdHx7JFE0",
    ]
    result = audit((references + pieces).join('\n'))
    result.exit_code.should eq(1)
    findings(result.stdout).should eq({
      "1Password reference to a vault that is not a placeholder" => (1..references.size).to_a,
      "26-character 1Password-style ID"                          => (references.size + 1..references.size + pieces.size).to_a,
    })
  end

  it "passes its own text given by --file" do
    result = audit("fine\n", ["--file", "scripts/check-disclosure.sh"])
    result.stdout.should contain("  clean\n")
    result.exit_code.should eq(0)
  end

  it "holds only the starter config and the fixtures to reserved hosts" do
    host = %("https://zedfish.io")
    audit(host).exit_code.should eq(0)
    audit(host, name: "config/starter.json").exit_code.should eq(1)
  end

  it "goes by Trellis's own names" do
    script = File.read(AUDIT)
    functions = script.scan(/^(\w+)\(\)/m).map(&.[1])
    functions.should_not be_empty
    functions.each(&.should(start_with("td_")))
    script.should_not match(/berth/i)
  end

  it "runs first in make check" do
    makefile = File.read(File.join(REPO, "Makefile"))
    makefile.should match(/^audit:\n\t\.\/scripts\/check-disclosure\.sh$/m)
    makefile.should match(/^check: audit$/m)
  end
end

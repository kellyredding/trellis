require "../spec_helper"

private REPO  = File.expand_path("../../../..", __DIR__)
private AUDIT = File.join(REPO, "scripts/check-disclosure.sh")

# Runs the audit over a throwaway repository holding one file, with the list of
# private terms at LIST, a path in the sandbox. HOME is the sandbox, so no run
# reaches a real list.
private def audit(notes : String, name : String = "notes.txt", terms : String = "zebrafish\n",
                  list : String = "denylist.txt",
                  named : Bool = true) : SpecHelper::Result
  SpecHelper.sandbox do |sandbox|
    repo = sandbox.root / "repo"
    SpecHelper.write_executable(repo / "scripts" / "check-disclosure.sh", File.read(AUDIT))
    {repo / name => notes, sandbox.root / list => terms}.each do |path, text|
      Dir.mkdir_p(path.parent)
      File.write(path.to_s, text)
    end
    Process.run("git", ["init", "-q", repo.to_s]).success?.should be_true

    stdout = IO::Memory.new
    stderr = IO::Memory.new
    env = {
      "HOME"               => sandbox.root.to_s,
      "TRELLIS_DENYLIST"   => named ? (sandbox.root / list).to_s : nil,
      "RK_NO_PRIVATE_LIST" => nil,
    } of String => String?
    status = Process.run((repo / "scripts" / "check-disclosure.sh").to_s,
      env: env, output: stdout, error: stderr, chdir: repo.to_s)
    SpecHelper::Result.new(stdout.to_s, stderr.to_s, status.exit_code? || 1)
  end
end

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

# Every text here with the shape of a leak is joined from two halves, or the
# audit would refuse this file.
describe "the disclosure audit" do
  it "keeps its allowances" do
    allowed = <<-JSON
      someone@example.com someone@mail.example.org someone@example.net
      op://V/I op://<vault>/<item> op://…/x op://Vault/x op://Example Vault/x
      op://Work/x op://Personal/x op://[^/]+/x
      example.1password.com <account>.1password.eu
      ABCDEFGHIJKLMNOPQRSTUVWXYZ 12345678901234567890123456
      /Users/me /Users/you /Users/someone /Users/Shared /Users/<name>
      "https://example.com" "https://app.test" "*.api.example.org" "example.1password.com"
      "com.kellyredding.trellis" "com.kellyredding.trellis.smoke"
      JSON
    result = audit(allowed, name: "fixtures/allowed.json")
    findings(result.stdout).should be_empty
    result.exit_code.should eq(0)
  end

  it "names the kind and line of each leak, never the text" do
    leaks = [
      "stranger@" + "zedfish.io",
      "op://" + "zed household/item",
      "zedfish." + "1password.com",
      "a1b2c3d4e5f6g" + "7h8i9j0k1l2m3",
      "/Users/" + "zed/notes",
      %("https://zedfish.io"),
      %("com.kellyredding.) + %(zedfish"),
      "/users/" + "zed/notes",
    ]
    result = audit(leaks.join('\n'), name: "fixtures/leaks.json")
    result.exit_code.should eq(1)
    findings(result.stdout).should eq({
      "email address"                           => [1],
      "1Password reference"                     => [2],
      "1Password account"                       => [3],
      "26-character ID"                         => [4],
      "home folder"                             => [5, 8],
      "host in a fixture or the starter config" => [6, 7],
    })
    result.stdout.should_not contain("zed")
  end

  it "passes the lines of ReleaseKit's files that have a leak's shape" do
    excused = [
      "rkkn_base=\"op://" + "$rkkn_vault_id/$rkkn_id\"",
      "echo \"  1. In your shell profile: export $RK_KEYSTORE_ITEM_VAR='op://" + "$rkkn_vault_name/$rkkn_title'\"",
      "    echo \"  1. In your shell profile: export $RK_SIGNING_OP_ITEM_VAR='op://" + "$rksi_vault/$rksi_title'\"",
      "8KiVflxA3HzaEsnmKcWnsnIaLaewdUbT5BaV+30019N8PE2rg+agIqPP72ciiDI" + "ufa8k2Vtaklxs",
      "35ps3VFspWUdm" + "8P1VtdHx7JFe0/fPlLT8awmdh6tM8hbKRlHiFonr02tvDjHLHqNDHhGAl1b9Ai/",
    ]
    result = audit(excused.join('\n'))
    findings(result.stdout).should be_empty
    result.exit_code.should eq(0)
  end

  it "finds those texts once they are a little changed" do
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
      "1Password reference" => (1..references.size).to_a,
      "26-character ID"     => (references.size + 1..references.size + pieces.size).to_a,
    })
  end

  it "holds only the starter config and the fixtures to reserved hosts" do
    host = %("https://zedfish.io")
    audit(host).exit_code.should eq(0)
    audit(host, name: "config/starter.json").exit_code.should eq(1)
  end

  it "looks for each term of its list, a pattern, in any case" do
    {true => "denylist.txt", false => ".trellis/denylist.txt"}.each do |named, list|
      result = audit("fine\na Zebra-Fish\n", terms: "# mine\nwalrus\nzebra.fish\n", list: list, named: named)
      result.exit_code.should eq(1), list
      findings(result.stdout).should eq({"denylisted term (line 3 of the list)" => [2]})
      result.stdout.downcase.should_not contain("zebra")
    end
  end

  it "runs first in make check" do
    makefile = File.read(File.join(REPO, "Makefile"))
    makefile.should match(/^audit:\n\t\.\/scripts\/check-disclosure\.sh$/m)
    makefile.should match(/^check: audit$/m)
  end
end

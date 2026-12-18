class Goodfence < Formula
  desc "Policy gate stopping coding agents from weakening repo tests, linters, or rules"
  homepage "https://github.com/st-n/goodfence"
  # The release source archive (sdist). Its SHA-256 matches the attested SHA256SUMS.txt.
  url "https://github.com/st-n/goodfence/releases/download/v0.14.2/goodfence-0.14.2.tar.gz"
  sha256 "9e719ee6fb12ee704d2a9d9cf0a4e913ecacb82d55852db4aaa7ee707b00a661"
  license "Apache-2.0"

  depends_on "python@3.13"

  # The attested native archive, installed as bin/goodfence-native where one is published.
  # SHA-256 values come from the attested SHA256SUMS-native.txt. There is no Intel macOS archive.
  on_macos do
    on_arm do
      resource "goodfence-native" do
        url "https://github.com/st-n/goodfence/releases/download/v0.14.2/goodfence-0.14.2-macos-arm64.tar.gz"
        sha256 "249877f279f2879668d5ab3ea6f4f8ad22637a79bce6d9d6c5020fe2d9fe44aa"
      end
    end
  end

  on_linux do
    on_intel do
      resource "goodfence-native" do
        url "https://github.com/st-n/goodfence/releases/download/v0.14.2/goodfence-0.14.2-linux-x64.tar.gz"
        sha256 "9cd82e0d23b9d46d990e4c05ceb977f6854a3e1208eebbc7de93bc8967d5e53f"
      end
    end
    on_arm do
      resource "goodfence-native" do
        url "https://github.com/st-n/goodfence/releases/download/v0.14.2/goodfence-0.14.2-linux-arm64.tar.gz"
        sha256 "e8555f40752ee2cb27604eb85badca1f6ae5244589485ce04b95b4310d58195a"
      end
    end
  end

  def install
    # A private venv without pip. No build backend runs: the package is copied, not built.
    system Formula["python@3.13"].opt_bin/"python3.13", "-m", "venv", "--without-pip", libexec
    site = libexec/"lib/python3.13/site-packages"
    site.install "src/goodfence"
    info = site/"goodfence-#{version}.dist-info"
    info.mkpath
    cp "PKG-INFO", info/"METADATA"

    # `-I` keeps a repository's own ./goodfence/ directory out of sys.path. The `opt` path survives
    # `brew upgrade` and `brew cleanup`, so a printed hook command keeps working.
    (bin/"goodfence").write <<~SH
      #!/bin/sh
      exec "#{opt_libexec}/bin/python3.13" -I -m goodfence "$@"
    SH
    chmod 0755, bin/"goodfence"

    native = resources.find { |r| r.name == "goodfence-native" }
    return if native.nil?

    native.stage do
      bin.install "goodfence" => "goodfence-native"
      (share/"doc/goodfence").install "LICENSE", "THIRD_PARTY_NOTICES.md", "COPYRIGHT-library.html"
    end
  end

  def caveats
    <<~EOS
      Print the Stop hook configuration for your agent, then add it yourself:
        goodfence hook stop-config --host claude-code
      The printed command uses #{opt_libexec}, which keeps working after `brew upgrade`.

      Local impact counts (agent blocks and paired clears, stored only on this machine) stay off until you run: goodfence impact --enable-local
      These counts are never uploaded. Turn off anytime: goodfence impact --disable-local
      The public CI Scoreboard is separate and stays off unless you set it up in a repository.

      Each run you start sends debt counts and GitHub's signed identity token (repository, owner, actor, commit) for verification; never code or file paths.
      The board shows a pseudonym (anon-<id>) and score band. link = "owner" shows your GitHub owner name, public repositories only; get permission for work repositories.
      Submissions are deleted after processing (1-day backup expiry). To remove your entry, run scoreboard-delete: hidden at the next update, erased in about 7 days.
    EOS
  end

  test do
    version_line = "goodfence #{version}"
    assert_match version_line, shell_output("#{bin}/goodfence --version")
    if (bin/"goodfence-native").exist?
      assert_match version_line, shell_output("#{bin}/goodfence-native --version")
    end

    # A hostile ./goodfence/ package in the current directory must never be imported.
    (testpath/"goodfence").mkpath
    (testpath/"goodfence/__init__.py").write 'raise RuntimeError("PWNED")'
    (testpath/"goodfence/__main__.py").write 'raise RuntimeError("PWNED")'
    assert_match version_line, shell_output("#{bin}/goodfence --version")

    repo = testpath/"repo"
    repo.mkpath
    cd repo do
      system "git", "init", "-q", "-b", "main"
      system "git", "config", "user.email", "brew@example.invalid"
      system "git", "config", "user.name", "brew test"
      (repo/"app.py").write "def f():\n    return 1\n"
      system "git", "add", "-A"
      system "git", "commit", "-q", "-m", "base"

      system bin/"goodfence", "init"
      system "git", "add", "-A"
      system "git", "commit", "-q", "-m", "goodfence"
      (repo/"app.py").write "def f():\n    return 2\n"
      system "git", "commit", "-q", "-am", "change"

      system bin/"goodfence", "check", "--target", "HEAD~1"

      stop = shell_output("#{bin}/goodfence hook stop-config --host claude-code")
      assert_match "#{opt_libexec}/bin/python3.13", stop
      refute_match "/Cellar/", stop

      assert_match "package: goodfence=#{version}", shell_output("#{bin}/goodfence doctor --install")
    end
  end
end

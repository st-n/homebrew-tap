class Goodfence < Formula
  desc "Policy gate stopping coding agents from weakening repo tests, linters, or rules"
  homepage "https://github.com/st-n/goodfence"
  # The release source archive (sdist). Its SHA-256 matches the attested SHA256SUMS.txt.
  url "https://github.com/st-n/goodfence/releases/download/v0.14.1/goodfence-0.14.1.tar.gz"
  sha256 "4db0509d39167661b6897fc532218f1b4d036d29cc5a47379055f866518de49c"
  license "Apache-2.0"

  depends_on "python@3.13"

  # The attested native archive, installed as bin/goodfence-native where one is published.
  # SHA-256 values come from the attested SHA256SUMS-native.txt. There is no Intel macOS archive.
  on_macos do
    on_arm do
      resource "goodfence-native" do
        url "https://github.com/st-n/goodfence/releases/download/v0.14.1/goodfence-0.14.1-macos-arm64.tar.gz"
        sha256 "60997f3ec5f3a5e964f1dbdf873d51c14f4301ce2d0458560435e06b6043d143"
      end
    end
  end

  on_linux do
    on_intel do
      resource "goodfence-native" do
        url "https://github.com/st-n/goodfence/releases/download/v0.14.1/goodfence-0.14.1-linux-x64.tar.gz"
        sha256 "1ad018e65ff0629cad6436f0eb844c218f7c555007018e68c741ec866498548f"
      end
    end
    on_arm do
      resource "goodfence-native" do
        url "https://github.com/st-n/goodfence/releases/download/v0.14.1/goodfence-0.14.1-linux-arm64.tar.gz"
        sha256 "a772b40240bf40fb139a454a84b2b8ccd7fda9139b2da0d0854420368c15c793"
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

class Backtrail < Formula
  desc "Decisions, steps and questions from coding-agent sessions, each with its source"
  homepage "https://github.com/touhi99/backtrail"
  version "0.3.1"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/touhi99/backtrail/releases/download/v0.3.1/backtrail-aarch64-apple-darwin.tar.gz"
      sha256 "3df6ba549da9d0bc289d74232f8fd1f5544937d0e9c2bbfff2a898fd5490011c"
    end
    on_intel do
      url "https://github.com/touhi99/backtrail/releases/download/v0.3.1/backtrail-x86_64-apple-darwin.tar.gz"
      sha256 "c77d6412c20f74a605ebffea1c5f0c307ef9d335cae9bb74efd3f5774b5156c8"
    end
  end

  on_linux do
    on_intel do
      url "https://github.com/touhi99/backtrail/releases/download/v0.3.1/backtrail-x86_64-unknown-linux-gnu.tar.gz"
      sha256 "cc7b007ccbe3f4e320ca5cdc91c1052470feff69d4e0d6df796412a198e62b76"
    end
  end

  uses_from_macos "python"

  def install
    libexec.install "backtrail", "skill"
    bin.install_symlink libexec/"backtrail"
    bin.install_symlink libexec/"backtrail" => "bt"
  end

  service do
    run [opt_libexec/"backtrail", "serve"]
    keep_alive true
    log_path var/"log/backtrail.log"
    error_log_path var/"log/backtrail.log"
  end

  def caveats
    <<~EOS
      Connect a coding agent, start the server, and build the index:
        bt hooks install --harness claude
        brew services start backtrail
        bt build

      Optional:
        an OpenAI-compatible embedding server on 127.0.0.1:8010   # semantic search
        brew install gh && gh auth login    # verify finished steps against GitHub PRs
    EOS
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/backtrail --version")
  end
end

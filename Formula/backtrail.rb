class Backtrail < Formula
  desc "Decisions, steps and questions from coding-agent sessions, each with its source"
  homepage "https://github.com/touhi99/backtrail"
  version "0.3.0"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/touhi99/backtrail/releases/download/v0.3.0/backtrail-aarch64-apple-darwin.tar.gz"
      sha256 "044658ec2f5f524b95fcab5d9564d53459c6be979d323cb4db381a5ab243ad78"
    end
    on_intel do
      url "https://github.com/touhi99/backtrail/releases/download/v0.3.0/backtrail-x86_64-apple-darwin.tar.gz"
      sha256 "4537a229cd81f33efb474f2be92abaaa3c06d4603ea2ce7aa9ef892c0b81e30b"
    end
  end

  on_linux do
    on_intel do
      url "https://github.com/touhi99/backtrail/releases/download/v0.3.0/backtrail-x86_64-unknown-linux-gnu.tar.gz"
      sha256 "c0434905757fe02063e8ce5de8d1d62269a48a7d0b2d385c3ceeb57ec6b1e0a3"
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

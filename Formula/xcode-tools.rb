# Homebrew formula. This repository is its own tap:
#   brew tap ezefranca/xcode-tools https://github.com/ezefranca/xcode-tools
#   brew trust ezefranca/xcode-tools   # Homebrew asks this once for a tap that is not its own
#   brew install xcode-tools
class XcodeTools < Formula
  desc "Lets agents and scripts read what Xcode shows only in its windows"
  homepage "https://github.com/ezefranca/xcode-tools"
  url "https://github.com/ezefranca/xcode-tools.git", tag: "v0.1.0"
  head "https://github.com/ezefranca/xcode-tools.git", branch: "main"

  depends_on xcode: ["16.0", :build]
  depends_on :macos

  def install
    system "swift", "build", "--disable-sandbox", "-c", "release"
    bin.install ".build/release/xcode-tools"
    # The agent skill; `xcode-tools skill` prints it.
    pkgshare.install "skills"
  end

  test do
    assert_equal version.to_s, shell_output("#{bin}/xcode-tools --version").strip
    assert_match "sync", shell_output("#{bin}/xcode-tools help")
  end
end

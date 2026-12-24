class Al < Formula
  desc "Self-hosted, formally verified systems programming language"
  homepage "https://g-cqd.github.io/al/"
  url "https://github.com/g-cqd/al.git",
      tag:      "v0.52.0",
      revision: "6a485aeac9000000000000000000000000000000"
  license "MIT"
  head "https://github.com/g-cqd/al.git", branch: "main"

  depends_on "llvm"

  def install
    ENV["AL_LLVM_LIB"] = "#{Formula["llvm"].opt_lib}/#{shared_library("libLLVM")}"
    system "bash", "seed/bootstrap.sh", "build/al"
    system "./build/al", "build", "-O3", "--auto", "std/bench/cli.al", "-o", "build/al-bench"

    bin.install "build/al"
    bin.install "build/al-bench"
    (share/"al").install "std"
  end

  test do
    system bin/"al", "--version"
    system bin/"al", "doctor"
    (testpath/"hello.al").write <<~AL
      proven mod hello

      use al.std.core.endian

      pub fun main() -> i32 {
          var buf = Span<u8>(stack: 4)
          buf[0] = 0
          buf[1] = 0
          buf[2] = 0
          buf[3] = 42
          Endian.loadBE32(buf, at: 0) == 42 ? 0 : 1
      }
    AL
    system bin/"al", "verify", "--auto", testpath/"hello.al"
    system bin/"al", "build", "-O2", "--auto", testpath/"hello.al", "-o", testpath/"hello"
    system testpath/"hello"
  end
end

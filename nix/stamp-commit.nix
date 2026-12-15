# The commits an executable was built from, written into a copy of the built
# executable.
#
# The Haskell build never knows a commit: committing would rebuild the whole
# package. The tip board carries a fixed-width slot for its own commit
# (TipBoard.Identity.commitSlot) and the wallet library it embeds carries one for
# its own (Cardano.Wallet.Tools.Wallet.Identity.commitSlot). This overwrites each
# slot's payload, so the cached build stays untouched, the result is the same
# executable byte for byte apart from the stamps, and `tip-board --version` states
# both commits. A slot found other than once fails the build.
{ pkgs }:
{
  exe,
  program,
  # the slots to stamp, each as { slot = "NAME-V1"; commit = "..."; }
  stamps,
}:
pkgs.runCommand "${program}-stamped"
  {
    nativeBuildInputs = [
      pkgs.coreutils
      pkgs.perl
    ];
    stampLines = builtins.concatStringsSep "\n" (map (s: "${s.slot} ${s.commit}") stamps);
    passthru.unstamped = exe;
    meta.mainProgram = program;
  }
  ''
    mkdir -p "$out/bin"
    cp ${exe}/bin/${program} "$out/bin/${program}"
    chmod u+w "$out/bin/${program}"
    perl -0777 -i -pe '
      BEGIN {
        for my $line (split /\n/, $ENV{stampLines}) {
          my ($slot, $commit) = split / /, $line;
          die "stamp: the commit must be 1 to 64 characters without # or NUL\n"
            if length($commit) < 1 or length($commit) > 64 or $commit =~ /[#\0]/;
          $payload{$slot} = $commit . ("#" x (64 - length($commit)));
          $count{$slot} = 0;
        }
      }
      for my $slot (keys %payload) {
        $count{$slot} += s/(\Q$slot\E:)unknown#{57}/$1$payload{$slot}/g;
      }
      END {
        for my $slot (keys %count) {
          die "stamp: expected one $slot slot, found $count{$slot}\n" unless $count{$slot} == 1;
        }
      }
    ' "$out/bin/${program}"
    # the stamp changes bytes, never the size
    [ "$(stat -c %s "$out/bin/${program}")" = "$(stat -c %s ${exe}/bin/${program})" ]
  ''

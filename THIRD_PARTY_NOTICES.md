# Third-party notices

## LAME 3.100

MP3Drop statically links **libmp3lame** from the LAME project (<https://lame.sourceforge.io>),
licensed under the **GNU Lesser General Public License v2 (or later)**. The full license text
ships inside the app as `Contents/Resources/LAME-COPYING.txt`.

LAME is used unmodified. Its source is downloaded and checksum-verified by
`scripts/build-lame.sh`. To relink MP3Drop against a different or modified LAME build,
replace `vendor/lame/lib/libmp3lame.a` (and `vendor/lame/include/lame/lame.h`) and run
`./build.sh`. The complete source code of MP3Drop is available in this repository.

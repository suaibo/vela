import 'package:flutter/foundation.dart'
    show LicenseEntry, LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;

/// Public version name shown in About Vela and checked against pubspec.yaml.
const String kVelaAppVersion = '1.0.0-beta.1';
const String kVelaLicenseName = 'MIT License';
const String kVelaCopyright = 'Copyright (c) 2026 suaibo';
const String kVelaRepoUrl = 'https://github.com/suaibo/vela';

const String kLicenseAssetPath = 'LICENSE';
const String kThirdPartyNoticesAssetPath = 'THIRD_PARTY_NOTICES.md';

const String _kThreeJsMitLicense = '''
Three.js (r170)
Upstream: https://github.com/mrdoob/three.js
Bundled path: assets/stage/vendor/three.module.min.js

The MIT License

Copyright © 2010-2024 three.js authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
''';

const String _kSilOfl11Text = '''
SIL OPEN FONT LICENSE Version 1.1 - 26 February 2007

PREAMBLE
The goals of the Open Font License (OFL) are to stimulate worldwide
development of collaborative font projects, to support the font creation
efforts of academic and linguistic communities, and to provide a free and
open framework in which fonts may be shared and improved in partnership
with others.

The OFL allows the licensed fonts to be used, studied, modified and
redistributed freely as long as they are not sold by themselves. The
fonts, including any derivative works, can be bundled, embedded,
redistributed and/or sold with any software provided that any reserved
names are not used by derivative works. The fonts and derivatives,
however, cannot be released under any other type of license. The
requirement for fonts to remain under this license does not apply
to any document created using the fonts or their derivatives.

DEFINITIONS
"Font Software" refers to the set of files released by the Copyright
Holder(s) under this license and clearly marked as such. This may
include source files, build scripts and documentation.

"Reserved Font Name" refers to any names specified as such after the
copyright statement(s).

"Original Version" refers to the collection of Font Software components as
distributed by the Copyright Holder(s).

"Modified Version" refers to any derivative made by adding to, deleting,
or substituting -- in part or in whole -- any of the components of the
Original Version, by changing formats or by porting the Font Software to a
new environment.

"Author" refers to any designer, engineer, programmer, technical
writer or other person who contributed to the Font Software.

PERMISSION & CONDITIONS
Permission is hereby granted, free of charge, to any person obtaining
a copy of the Font Software, to use, study, copy, merge, embed, modify,
redistribute, and sell modified and unmodified copies of the Font
Software, subject to the following conditions:

1) Neither the Font Software nor any of its individual components,
in Original or Modified Versions, may be sold by itself.

2) Original or Modified Versions of the Font Software may be bundled,
embedded, redistributed and/or sold with any software, provided that each
copy contains the above copyright notice and this license. These can be
included either as stand-alone text files, human-readable headers or
in the appropriate machine-readable metadata fields within text or
binary files as long as those fields can be easily viewed by the user.

3) No Modified Version of the Font Software may use the Reserved Font
Name(s) unless explicit written permission is granted by the Copyright
Holder. This restriction only applies to the primary font name as
specified to the Copyright Holder.

4) The name(s) of the Copyright Holder(s) or the Author(s) of the Font
Software shall not be used to endorse or promote products derived from
this Font Software without specific prior written permission.

5) The Font Software, modified or unmodified, in part or in whole,
must be distributed using this same license, and must not be
redistributed under any other license. The requirement for fonts to
remain under this license does not apply to any document created
using the Font Software.

TERMINATION
This license becomes null and void if any of the above conditions are
not met.

DISCLAIMER
THE FONT SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE COPYRIGHT HOLDER BE LIABLE FOR ANY CLAIM, DAMAGES OR
OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.
''';

const String _kJetBrainsMonoLicense = '''
JetBrains Mono (Version 2.304)
Copyright 2020 The JetBrains Mono Project Authors (https://github.com/JetBrains/JetBrainsMono)
Bundled paths: assets/fonts/JetBrainsMono-*.ttf

$_kSilOfl11Text''';

const String _kPlusJakartaSansLicense = '''
Plus Jakarta Sans (Version 2.071)
Copyright 2020 The Plus Jakarta Sans Project Authors (https://github.com/tokotype/PlusJakartaSans)
Bundled paths: assets/fonts/PlusJakartaSans-*.ttf

$_kSilOfl11Text''';

bool _velaLicensesRegistered = false;

/// Registers Vela's own MIT license and bundled third-party asset licenses
/// (Three.js, JetBrains Mono, Plus Jakarta Sans, and THIRD_PARTY_NOTICES.md)
/// with Flutter's [LicenseRegistry] so they appear in `showLicensePage`.
void registerVelaThirdPartyLicenses() {
  if (_velaLicensesRegistered) return;
  _velaLicensesRegistered = true;

  LicenseRegistry.addLicense(() async* {
    final velaLicense = await _loadAssetOrFallback(
      kLicenseAssetPath,
      'MIT License\n\n$kVelaCopyright',
    );
    yield LicenseEntryWithLineBreaks(<String>['Vela'], velaLicense);
    yield const LicenseEntryWithLineBreaks(
      <String>['Three.js'],
      _kThreeJsMitLicense,
    );
    yield const LicenseEntryWithLineBreaks(
      <String>['JetBrains Mono'],
      _kJetBrainsMonoLicense,
    );
    yield const LicenseEntryWithLineBreaks(
      <String>['Plus Jakarta Sans'],
      _kPlusJakartaSansLicense,
    );

    final notices = await _loadAssetOrFallback(
      kThirdPartyNoticesAssetPath,
      '',
    );
    if (notices.isNotEmpty) {
      yield LicenseEntryWithLineBreaks(
        <String>['Third-Party Notices'],
        notices,
      );
    }
  });
}

Future<String> _loadAssetOrFallback(String path, String fallback) async {
  try {
    return await rootBundle.loadString(path);
  } catch (_) {
    return fallback;
  }
}

/// Loads both the repository `LICENSE` and `THIRD_PARTY_NOTICES.md` bundled in
/// Flutter assets for direct offline inspection in [VelaLicensesScreen].
Future<({String mitLicense, String thirdPartyNotices})> loadBundledNotices() async {
  final results = await Future.wait<String>(<Future<String>>[
    _loadAssetOrFallback(kLicenseAssetPath, 'MIT License\n\n$kVelaCopyright'),
    _loadAssetOrFallback(
      kThirdPartyNoticesAssetPath,
      '$_kThreeJsMitLicense\n\n$_kJetBrainsMonoLicense\n\n$_kPlusJakartaSansLicense',
    ),
  ]);
  return (mitLicense: results[0], thirdPartyNotices: results[1]);
}

/// Helper for tests to check if a package name exists in a collected stream.
bool hasRegisteredLicensePackage(
  Iterable<LicenseEntry> entries,
  String packageName,
) {
  return entries.any((entry) => entry.packages.contains(packageName));
}

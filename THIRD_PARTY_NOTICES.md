# Third-party notices

Teum's project license applies to the project's own work. The components below retain their respective licenses.

## Material in this repository

- **English recovery words.** [The 2,048-word list](shared/resources/bip39-english.txt) matches the [BIP 39 English list](https://github.com/bitcoin/bips/blob/master/bip-0039/english.txt) and the [python-mnemonic reference list](https://github.com/trezor/python-mnemonic/blob/master/src/mnemonic/wordlist/english.txt) byte for byte. Copyright (c) 2013-2016 Pavol Rusnak. See the [MIT license](licenses/bip39-english-MIT.txt). Teum uses its own 20-word recovery format.
- **Desktop panel.** The panel layout and notch geometry draw on llmux Islands. [The desktop notice](desktop/NOTICE) includes both copyright notices and the MIT license. The desktop packaging script copies it into both application packages.

## Dependencies used when building Teum

**Rust.** The [crate inventory](licenses/rust-dependencies.md) identifies each external package version in the two Cargo lockfiles and links to its release. The lockfiles include target-specific packages and build tools. Cargo fetches these dependencies separately.

- For crates offering Apache-2.0 as an alternative, the license text provided here is the [Apache License, Version 2.0](licenses/Apache-2.0.txt). Upstream license choices remain available.
- [Additional license texts and notices](licenses/rust-notices.txt) cover MIT, ISC, BSD-3-Clause, Unicode and Community Data License Agreement terms. These include the additional Unicode terms for `unicode-ident`, the notices for `ring` and its BoringSSL code, and the trust root data in `webpki-roots`.
- The [Rust standard library](https://github.com/rust-lang/rust/blob/main/COPYRIGHT) comes from the selected Rust toolchain. Its dependencies can vary by release and target.

**Android.** The APK build includes the Kotlin standard library. Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors. See the [Kotlin copyright notice](https://github.com/JetBrains/kotlin/blob/v2.2.0/license/COPYRIGHT.txt) and the [Apache License, Version 2.0](licenses/Apache-2.0.txt).

**Apple platforms.** The Swift packages in this repository are local. Teum links Apple frameworks supplied by the operating system.

**Linux.** The desktop host uses separately installed system packages including PyGObject, GTK, WebKitGTK and GStreamer. See the [Linux requirements](desktop/linux/README.md) for the runtime components.

## Distributing a build

Include these notices, the linked local license texts and the desktop notice with redistributed builds that use the corresponding components. Check the versions and licenses of any additional libraries packaged by your toolchain or installer.

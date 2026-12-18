# Rust dependency inventory

This list covers the registry packages pinned in the [core lockfile](../Cargo.lock) and [desktop lockfile](../desktop/engine/Cargo.lock). It includes build tools and target-specific dependencies. Which packages are compiled depends on the target and feature flags. The package names link to the corresponding crate releases.

See [third-party notices](../THIRD_PARTY_NOTICES.md) for license texts and distribution details.

| Crate | Version | Manifest license | Lockfiles |
|---|---|---|---|
| [aead](https://crates.io/crates/aead/0.5.2) | 0.5.2 | `MIT OR Apache-2.0` | Core, Desktop |
| [aes](https://crates.io/crates/aes/0.8.4) | 0.8.4 | `MIT OR Apache-2.0` | Core, Desktop |
| [aes-gcm](https://crates.io/crates/aes-gcm/0.10.3) | 0.10.3 | `Apache-2.0 OR MIT` | Core, Desktop |
| [android_system_properties](https://crates.io/crates/android_system_properties/0.1.6) | 0.1.6 | `MIT OR Apache-2.0` | Desktop |
| [autocfg](https://crates.io/crates/autocfg/1.5.1) | 1.5.1 | `Apache-2.0 OR MIT` | Desktop |
| [base64](https://crates.io/crates/base64/0.22.1) | 0.22.1 | `MIT OR Apache-2.0` | Core, Desktop |
| [bitflags](https://crates.io/crates/bitflags/2.13.2) | 2.13.2 | `MIT OR Apache-2.0` | Desktop |
| [block-buffer](https://crates.io/crates/block-buffer/0.10.4) | 0.10.4 | `MIT OR Apache-2.0` | Core, Desktop |
| [bumpalo](https://crates.io/crates/bumpalo/3.20.4) | 3.20.4 | `MIT OR Apache-2.0` | Desktop |
| [cc](https://crates.io/crates/cc/1.11.3) | 1.11.3 | `MIT OR Apache-2.0` | Desktop |
| [cfg-if](https://crates.io/crates/cfg-if/1.0.5) | 1.0.5 | `MIT OR Apache-2.0` | Core, Desktop |
| [chrono](https://crates.io/crates/chrono/0.4.45) | 0.4.45 | `MIT OR Apache-2.0` | Desktop |
| [cipher](https://crates.io/crates/cipher/0.4.4) | 0.4.4 | `MIT OR Apache-2.0` | Core, Desktop |
| [core-foundation](https://crates.io/crates/core-foundation/0.10.1) | 0.10.1 | `MIT OR Apache-2.0` | Desktop |
| [core-foundation-sys](https://crates.io/crates/core-foundation-sys/0.8.7) | 0.8.7 | `MIT OR Apache-2.0` | Desktop |
| [cpufeatures](https://crates.io/crates/cpufeatures/0.2.17) | 0.2.17 | `MIT OR Apache-2.0` | Core, Desktop |
| [crypto-common](https://crates.io/crates/crypto-common/0.1.7) | 0.1.7 | `MIT OR Apache-2.0` | Core, Desktop |
| [ctr](https://crates.io/crates/ctr/0.9.2) | 0.9.2 | `MIT OR Apache-2.0` | Core, Desktop |
| [digest](https://crates.io/crates/digest/0.10.7) | 0.10.7 | `MIT OR Apache-2.0` | Core, Desktop |
| [displaydoc](https://crates.io/crates/displaydoc/0.2.7) | 0.2.7 | `MIT OR Apache-2.0` | Desktop |
| [find-msvc-tools](https://crates.io/crates/find-msvc-tools/0.1.15) | 0.1.15 | `MIT OR Apache-2.0` | Desktop |
| [form_urlencoded](https://crates.io/crates/form_urlencoded/1.2.3) | 1.2.3 | `MIT OR Apache-2.0` | Desktop |
| [generic-array](https://crates.io/crates/generic-array/0.14.7) | 0.14.7 | `MIT` | Core, Desktop |
| [getrandom](https://crates.io/crates/getrandom/0.2.17) | 0.2.17 | `MIT OR Apache-2.0` | Core, Desktop |
| [ghash](https://crates.io/crates/ghash/0.5.1) | 0.5.1 | `Apache-2.0 OR MIT` | Core, Desktop |
| [hmac](https://crates.io/crates/hmac/0.12.1) | 0.12.1 | `MIT OR Apache-2.0` | Core, Desktop |
| [iana-time-zone](https://crates.io/crates/iana-time-zone/0.1.65) | 0.1.65 | `MIT OR Apache-2.0` | Desktop |
| [iana-time-zone-haiku](https://crates.io/crates/iana-time-zone-haiku/0.1.2) | 0.1.2 | `MIT OR Apache-2.0` | Desktop |
| [icu_collections](https://crates.io/crates/icu_collections/2.4.0) | 2.4.0 | `Unicode-3.0` | Desktop |
| [icu_locale_core](https://crates.io/crates/icu_locale_core/2.4.0) | 2.4.0 | `Unicode-3.0` | Desktop |
| [icu_normalizer](https://crates.io/crates/icu_normalizer/2.4.0) | 2.4.0 | `Unicode-3.0` | Desktop |
| [icu_normalizer_data](https://crates.io/crates/icu_normalizer_data/2.4.0) | 2.4.0 | `Unicode-3.0` | Desktop |
| [icu_properties](https://crates.io/crates/icu_properties/2.4.0) | 2.4.0 | `Unicode-3.0` | Desktop |
| [icu_properties_data](https://crates.io/crates/icu_properties_data/2.4.0) | 2.4.0 | `Unicode-3.0` | Desktop |
| [icu_provider](https://crates.io/crates/icu_provider/2.4.0) | 2.4.0 | `Unicode-3.0` | Desktop |
| [idna](https://crates.io/crates/idna/1.1.0) | 1.1.0 | `MIT OR Apache-2.0` | Desktop |
| [idna_adapter](https://crates.io/crates/idna_adapter/1.2.2) | 1.2.2 | `Apache-2.0 OR MIT` | Desktop |
| [inout](https://crates.io/crates/inout/0.1.4) | 0.1.4 | `MIT OR Apache-2.0` | Core, Desktop |
| [itoa](https://crates.io/crates/itoa/1.0.19) | 1.0.19 | `MIT OR Apache-2.0` | Core, Desktop |
| [js-sys](https://crates.io/crates/js-sys/0.3.91) | 0.3.91 | `MIT OR Apache-2.0` | Desktop |
| [libc](https://crates.io/crates/libc/0.2.191) | 0.2.191 | `MIT OR Apache-2.0` | Core, Desktop |
| [litemap](https://crates.io/crates/litemap/0.8.3) | 0.8.3 | `Unicode-3.0` | Desktop |
| [log](https://crates.io/crates/log/0.4.35) | 0.4.35 | `MIT OR Apache-2.0` | Desktop |
| [memchr](https://crates.io/crates/memchr/2.8.4) | 2.8.4 | `Unlicense OR MIT` | Core, Desktop |
| [num-traits](https://crates.io/crates/num-traits/0.2.19) | 0.2.19 | `MIT OR Apache-2.0` | Desktop |
| [once_cell](https://crates.io/crates/once_cell/1.21.4) | 1.21.4 | `MIT OR Apache-2.0` | Desktop |
| [opaque-debug](https://crates.io/crates/opaque-debug/0.3.1) | 0.3.1 | `MIT OR Apache-2.0` | Core, Desktop |
| [percent-encoding](https://crates.io/crates/percent-encoding/2.3.2) | 2.3.2 | `MIT OR Apache-2.0` | Desktop |
| [polyval](https://crates.io/crates/polyval/0.6.2) | 0.6.2 | `Apache-2.0 OR MIT` | Core, Desktop |
| [potential_utf](https://crates.io/crates/potential_utf/0.1.6) | 0.1.6 | `Unicode-3.0` | Desktop |
| [proc-macro2](https://crates.io/crates/proc-macro2/1.0.107) | 1.0.107 | `MIT OR Apache-2.0` | Core, Desktop |
| [quote](https://crates.io/crates/quote/1.0.47) | 1.0.47 | `MIT OR Apache-2.0` | Core, Desktop |
| [rand_core](https://crates.io/crates/rand_core/0.6.4) | 0.6.4 | `MIT OR Apache-2.0` | Core, Desktop |
| [ring](https://crates.io/crates/ring/0.17.14) | 0.17.14 | `Apache-2.0 AND ISC` | Desktop |
| [rustls](https://crates.io/crates/rustls/0.23.46) | 0.23.46 | `Apache-2.0 OR ISC OR MIT` | Desktop |
| [rustls-pki-types](https://crates.io/crates/rustls-pki-types/1.16.0) | 1.16.0 | `MIT OR Apache-2.0` | Desktop |
| [rustls-webpki](https://crates.io/crates/rustls-webpki/0.103.17) | 0.103.17 | `ISC` | Desktop |
| [rustversion](https://crates.io/crates/rustversion/1.0.23) | 1.0.23 | `MIT OR Apache-2.0` | Desktop |
| [security-framework](https://crates.io/crates/security-framework/3.7.0) | 3.7.0 | `MIT OR Apache-2.0` | Desktop |
| [security-framework-sys](https://crates.io/crates/security-framework-sys/2.17.0) | 2.17.0 | `MIT OR Apache-2.0` | Desktop |
| [serde](https://crates.io/crates/serde/1.0.228) | 1.0.228 | `MIT OR Apache-2.0` | Core, Desktop |
| [serde_core](https://crates.io/crates/serde_core/1.0.228) | 1.0.228 | `MIT OR Apache-2.0` | Core, Desktop |
| [serde_derive](https://crates.io/crates/serde_derive/1.0.228) | 1.0.228 | `MIT OR Apache-2.0` | Core, Desktop |
| [serde_json](https://crates.io/crates/serde_json/1.0.156) | 1.0.156 | `MIT OR Apache-2.0` | Core, Desktop |
| [sha2](https://crates.io/crates/sha2/0.10.9) | 0.10.9 | `MIT OR Apache-2.0` | Core, Desktop |
| [shlex](https://crates.io/crates/shlex/2.0.1) | 2.0.1 | `MIT OR Apache-2.0` | Desktop |
| [smallvec](https://crates.io/crates/smallvec/1.16.6) | 1.16.6 | `MIT OR Apache-2.0` | Desktop |
| [stable_deref_trait](https://crates.io/crates/stable_deref_trait/1.2.1) | 1.2.1 | `MIT OR Apache-2.0` | Desktop |
| [subtle](https://crates.io/crates/subtle/2.6.1) | 2.6.1 | `BSD-3-Clause` | Core, Desktop |
| [syn](https://crates.io/crates/syn/2.0.119) | 2.0.119 | `MIT OR Apache-2.0` | Core, Desktop |
| [syn](https://crates.io/crates/syn/3.0.10) | 3.0.10 | `MIT OR Apache-2.0` | Desktop |
| [synstructure](https://crates.io/crates/synstructure/0.14.0) | 0.14.0 | `MIT` | Desktop |
| [tinystr](https://crates.io/crates/tinystr/0.8.5) | 0.8.5 | `Unicode-3.0` | Desktop |
| [typenum](https://crates.io/crates/typenum/1.20.1) | 1.20.1 | `MIT OR Apache-2.0` | Core, Desktop |
| [unicode-ident](https://crates.io/crates/unicode-ident/1.0.27) | 1.0.27 | `(MIT OR Apache-2.0) AND Unicode-3.0` | Core, Desktop |
| [unicode-segmentation](https://crates.io/crates/unicode-segmentation/1.13.3) | 1.13.3 | `MIT OR Apache-2.0` | Core, Desktop |
| [universal-hash](https://crates.io/crates/universal-hash/0.5.1) | 0.5.1 | `MIT OR Apache-2.0` | Core, Desktop |
| [untrusted](https://crates.io/crates/untrusted/0.9.0) | 0.9.0 | `ISC` | Desktop |
| [ureq](https://crates.io/crates/ureq/2.12.1) | 2.12.1 | `MIT OR Apache-2.0` | Desktop |
| [url](https://crates.io/crates/url/2.5.9) | 2.5.9 | `MIT OR Apache-2.0` | Desktop |
| [utf8_iter](https://crates.io/crates/utf8_iter/1.1.0) | 1.1.0 | `Apache-2.0 OR MIT` | Desktop |
| [utf_types](https://crates.io/crates/utf_types/1.0.0) | 1.0.0 | `Apache-2.0 OR MIT` | Desktop |
| [version_check](https://crates.io/crates/version_check/0.9.5) | 0.9.5 | `MIT OR Apache-2.0` | Core, Desktop |
| [wasi-0.11.1+wasi-snapshot](https://crates.io/crates/wasi-0.11.1+wasi-snapshot/preview1) | preview1 | `Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT` | Core, Desktop |
| [wasm-bindgen](https://crates.io/crates/wasm-bindgen/0.2.114) | 0.2.114 | `MIT OR Apache-2.0` | Desktop |
| [wasm-bindgen-macro](https://crates.io/crates/wasm-bindgen-macro/0.2.114) | 0.2.114 | `MIT OR Apache-2.0` | Desktop |
| [wasm-bindgen-macro-support](https://crates.io/crates/wasm-bindgen-macro-support/0.2.114) | 0.2.114 | `MIT OR Apache-2.0` | Desktop |
| [wasm-bindgen-shared](https://crates.io/crates/wasm-bindgen-shared/0.2.114) | 0.2.114 | `MIT OR Apache-2.0` | Desktop |
| [webpki-roots](https://crates.io/crates/webpki-roots/0.26.11) | 0.26.11 | `CDLA-Permissive-2.0` | Desktop |
| [webpki-roots](https://crates.io/crates/webpki-roots/1.0.12) | 1.0.12 | `CDLA-Permissive-2.0` | Desktop |
| [windows-core](https://crates.io/crates/windows-core/0.62.2) | 0.62.2 | `MIT OR Apache-2.0` | Desktop |
| [windows-implement](https://crates.io/crates/windows-implement/0.60.2) | 0.60.2 | `MIT OR Apache-2.0` | Desktop |
| [windows-interface](https://crates.io/crates/windows-interface/0.59.3) | 0.59.3 | `MIT OR Apache-2.0` | Desktop |
| [windows-link](https://crates.io/crates/windows-link/0.2.1) | 0.2.1 | `MIT OR Apache-2.0` | Desktop |
| [windows-result](https://crates.io/crates/windows-result/0.4.1) | 0.4.1 | `MIT OR Apache-2.0` | Desktop |
| [windows-strings](https://crates.io/crates/windows-strings/0.5.1) | 0.5.1 | `MIT OR Apache-2.0` | Desktop |
| [windows-sys](https://crates.io/crates/windows-sys/0.52.0) | 0.52.0 | `MIT OR Apache-2.0` | Desktop |
| [windows-targets](https://crates.io/crates/windows-targets/0.52.6) | 0.52.6 | `MIT OR Apache-2.0` | Desktop |
| [windows_aarch64_gnullvm](https://crates.io/crates/windows_aarch64_gnullvm/0.52.6) | 0.52.6 | `MIT OR Apache-2.0` | Desktop |
| [windows_aarch64_msvc](https://crates.io/crates/windows_aarch64_msvc/0.52.6) | 0.52.6 | `MIT OR Apache-2.0` | Desktop |
| [windows_i686_gnu](https://crates.io/crates/windows_i686_gnu/0.52.6) | 0.52.6 | `MIT OR Apache-2.0` | Desktop |
| [windows_i686_gnullvm](https://crates.io/crates/windows_i686_gnullvm/0.52.6) | 0.52.6 | `MIT OR Apache-2.0` | Desktop |
| [windows_i686_msvc](https://crates.io/crates/windows_i686_msvc/0.52.6) | 0.52.6 | `MIT OR Apache-2.0` | Desktop |
| [windows_x86_64_gnu](https://crates.io/crates/windows_x86_64_gnu/0.52.6) | 0.52.6 | `MIT OR Apache-2.0` | Desktop |
| [windows_x86_64_gnullvm](https://crates.io/crates/windows_x86_64_gnullvm/0.52.6) | 0.52.6 | `MIT OR Apache-2.0` | Desktop |
| [windows_x86_64_msvc](https://crates.io/crates/windows_x86_64_msvc/0.52.6) | 0.52.6 | `MIT OR Apache-2.0` | Desktop |
| [writeable](https://crates.io/crates/writeable/0.6.4) | 0.6.4 | `Unicode-3.0` | Desktop |
| [yoke](https://crates.io/crates/yoke/0.8.4) | 0.8.4 | `Unicode-3.0` | Desktop |
| [yoke-derive](https://crates.io/crates/yoke-derive/0.8.4) | 0.8.4 | `Unicode-3.0` | Desktop |
| [zerofrom](https://crates.io/crates/zerofrom/0.1.8) | 0.1.8 | `Unicode-3.0` | Desktop |
| [zerofrom-derive](https://crates.io/crates/zerofrom-derive/0.1.8) | 0.1.8 | `Unicode-3.0` | Desktop |
| [zeroize](https://crates.io/crates/zeroize/1.9.2) | 1.9.2 | `Apache-2.0 OR MIT` | Core, Desktop |
| [zerotrie](https://crates.io/crates/zerotrie/0.2.5) | 0.2.5 | `Unicode-3.0` | Desktop |
| [zerovec](https://crates.io/crates/zerovec/0.11.9) | 0.11.9 | `Unicode-3.0` | Desktop |
| [zerovec-derive](https://crates.io/crates/zerovec-derive/0.11.7) | 0.11.7 | `Unicode-3.0` | Desktop |
| [zmij](https://crates.io/crates/zmij/1.0.23) | 1.0.23 | `MIT` | Core, Desktop |

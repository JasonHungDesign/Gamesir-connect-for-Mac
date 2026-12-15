# Controller adapter groundwork (unreleased)

Only Super Nova USB wired Xbox configuration has hardware verification. Windows enumeration
entries and artwork registration do **not** mean the corresponding controller is writable on Mac.

| Windows model key | Wire family / implementation evidence | Current integration |
| --- | --- | --- |
| T4NPro | SAPJoy, proxy `gl` | Existing Super Nova adapter; USB wired verified |
| T4N | USB FF7A, C3 and F1 query candidates | Experimental single-key editor, firmware compatibility unknown |
| T4N2 | USB 100F, Windows GetKeyMappingHSV, command F1 | Experimental single-key editor, including L4/R4, hardware verification pending |
| C2 | `Ro`, proxy `ys`; 0x0F segmented profiles | Read/write packet codec ported, not attached to HID |
| T3Lite | `Ro`, proxy `Ds`; feature subset differs | Shared packet codec, not attached to HID |
| T3Pro | SAPJoy proxy `ul`, different hardware identity | Registered separately; no Super Nova writes |
| N2S / T3XS | Proxies `hf` / `Mf` | Model, identity and cover registration; payload port pending |
| T3CE / G7ProCE / K2_8K | Proxies `T_` / `Vh` / `jg` | Model, identity and cover registration; payload port pending |

## Adding a model

1. Add its **configuration interface** to `SwiftUI/Resources/controller-identities.json`.
   Include model key, display name, VID/PID, usage page, connection mode, deviceTypeID,
   themeID and relative Windows assets folder. Do not identify a controller from a shared
   receiver PID or the generic Xbox identity alone.
2. Register its protocol family in `ControllerAdapter.swift`. Keep its hardware identity,
   wire codec, feature capabilities and artwork separate. Exported diagnostics contain
   candidate adapter metadata, but never treat this as a successful handshake.
3. Import supplied front covers with:
   `python3 SwiftUI/tools/import-controller-art.py /path/to/assets/controllers`
   The script imports only catalog-referenced PNG covers, generates empty scene metadata
   and records hashes. No DLL, executable or firmware is bundled. It does not invent
   hotspots or back views. Add measured parts/masks separately before enabling interactions.
4. Verify report IDs, lengths, usage page and ACK routing on the target Mac. Then implement
   model-specific configuration parsing and feature gates. C2/T3Lite packets use a 6-byte
   header, 58-byte chunks and big-endian offsets; they are **not** C3 packets.
5. Read a complete original profile, preserve unknown bytes, change one field, write and
   read it back. Verify active profile, persistence after reconnect and rejection of malformed
   replies before enabling UI editing. Never route another model through the Super Nova
   mapping or lighting layout merely because its VID/PID is known.
6. Submit the HID export, exact model/firmware/mode, test results and artwork mapping.
   Update both READMEs only with verified claims. Package/release verification is separate.

The candidate preview appears only when enumeration resolves to one model and one assets
folder. Ambiguous shared IDs or color themes keep the neutral connection guide. Outside the two experimental wired Nova editors, unverified configuration controls remain disabled. This preserves a visible distinction between registered artwork and
working hardware support.

## Evidence

Packet definitions: Windows GameSir Connect 1.14.5 `host/ui/main.js`, `Ro` builder and
`ys` / `Ds` call sites. Artwork: Windows `assets/controllers`, supplied by the maintainer;
see `SwiftUI/Resources/ControllerArt/manifest.json` for relative source paths and SHA-256.
The source package remains external to this repository. See README for intellectual property.

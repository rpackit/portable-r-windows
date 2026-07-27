# runtime-win

Build and verify relocatable Windows R runtimes for **rpackit** from official
CRAN installers.

The repository name is intentionally short. Release artifacts retain the
`portable-r-windows-*` prefix so existing metadata and checksums remain
compatible.

## Prototype guarantees

- x86_64 Windows runtime built from an official R installer;
- installer SHA-256, Authenticode signer, and timestamp verified before
  execution;
- no runtime binaries committed to Git;
- local package library configured in `etc/Rprofile.site`;
- `Rscript.exe`, `R.home()`, and `.libPaths()` verified;
- pure-R source package installation verified;
- initial execution from a path containing spaces;
- a second verification after moving the runtime;
- ZIP with portable POSIX entry separators, SHA-256 sidecar, and schema-ready
  artifact metadata.

## Build

```powershell
.\scripts\build.ps1 -RVersion "4.6.1"
```

Corrected immutable archive revisions use tags such as `v4.6.1-r1` while
retaining the R-versioned artifact filename. The build metadata records that
exact tag. Existing release assets are never overwritten.

Builds are intentionally restricted to versions pinned in
`trusted-installers.json`. Adding an R version requires recording its official
CRAN URLs, SHA-256, and exact Authenticode signer subject.

Outputs are written to `dist/`, which is ignored by Git. The installer runs
silently into a repository-local staging directory; the script removes its
uninstaller artifacts and never requires the end user to install R.

## Verify an existing runtime

```powershell
.\scripts\verify.ps1 -RuntimePath "dist\portable-r-windows-x86_64-4.6.1"
```

## Scope

This first milestone is Windows x86_64 only. Rtools, ARM64, code signing, and
automatic GitHub Releases remain future work.

## License

The build automation is MIT licensed. R itself is redistributed under
GPL-2 | GPL-3 and retains the license files included by the official installer.

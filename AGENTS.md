# Repository instructions

Native build and verification work requires Windows PowerShell.

- Do not commit installers or runtime archives.
- Keep every recursive delete inside the resolved output directory.
- Test `Rscript.exe`, runtime-local library paths, relocation, and paths with spaces.
- Publish binary artifacts only through GitHub Actions or Releases.

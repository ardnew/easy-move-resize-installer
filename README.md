# Easy Move+Resize - Build and Codesign Script

## Overview

This script automates the build and codesigning process for the [Easy Move+Resize](https://github.com/dmarcotte/easy-move-resize) macOS application.

## What It Does

The script performs the following steps:

1. **Repository Management**: Clones the repository if not present, or updates an existing local copy
2. **Xcode Tools Verification**: Checks for Xcode command line tools and prompts to install if missing
3. **Build**: Compiles the application using `xcodebuild` with Release configuration
4. **Certificate Management**: Checks for an existing codesigning certificate, or creates a self-signed certificate if needed, and imports it with necessary trust settings
5. **Codesigning**: Signs the built application with the certificate
6. **Verification**: Verifies the signature is valid
7. **Override Quarantine**: Clears the `com.apple.quarantine` extended attribute (`xattr`) set on our self-signed application.
8. **Installation**: Prompts the user for installing the signed application to `/Applications`

## Quick Usage

```bash
bash <( curl -o- https://raw.githubusercontent.com/ardnew/easy-move-resize-installer/refs/heads/main/build-and-sign.sh )
```

## Requirements

- macOS operating system
- Git (usually pre-installed on macOS)

## Cleaning Up

To start fresh:

1. Remove the source directory:

   ```bash
   rm -rf ~/Library/Caches/com.github.dmarcotte/easy-move-resize
   ```

2. (Optional) Remove the self-signed certificate from your keychain:
   - Open Keychain Access application
   - Search for "EasyMoveResize-SelfSigned"
   - Right-click and delete the certificate and private key

## License

This script is provided as-is for building the Easy Move+Resize application, which is licensed under the MIT License.

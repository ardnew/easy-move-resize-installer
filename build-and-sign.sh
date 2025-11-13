#!/bin/bash

# Easy Move+Resize - Build and Codesign Script
# This script automates building and codesigning the Easy Move+Resize macOS application

set -e # Exit on error

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
DEFAULT_SOURCE_DIR="${HOME}/Library/Caches/com.github.dmarcotte/easy-move-resize"
DEFAULT_REPO_URL="https://github.com/dmarcotte/easy-move-resize"
CERT_NAME="EasyMoveResize-SelfSigned"
APP_NAME="Easy Move+Resize"

# Parse command-line arguments
SOURCE_DIR="${1:-$DEFAULT_SOURCE_DIR}"
REPO_URL="${2:-$DEFAULT_REPO_URL}"

# Expand tilde in SOURCE_DIR
SOURCE_DIR="${SOURCE_DIR/#\~/$HOME}"

echo -e "${BLUE}================================================${NC}"
echo -e "${BLUE}Easy Move+Resize - Build and Codesign Script${NC}"
echo -e "${BLUE}================================================${NC}"
echo ""
echo -e "${BLUE}Configuration:${NC}"
echo -e "  Source Directory: ${SOURCE_DIR}"
echo -e "  Repository URL: ${REPO_URL}"
echo ""

# Function to print status messages
print_status() {
  echo -e "${GREEN}==>${NC} $1"
}

print_error() {
  echo -e "${RED}Error:${NC} $1" >&2
}

print_warning() {
  echo -e "${YELLOW}Warning:${NC} $1"
}

# Step 1: Clone or update repository
print_status "Checking repository..."

if [ ! -d "${SOURCE_DIR}" ]; then
  print_status "Source directory does not exist. Cloning repository..."
  mkdir -p "$(dirname "${SOURCE_DIR}")"
  if ! git clone "${REPO_URL}" "${SOURCE_DIR}"; then
    print_error "Failed to clone repository from ${REPO_URL}"
    exit 1
  fi
  print_status "Repository cloned successfully"
else
  print_status "Source directory exists. Checking remotes..."
  cd "${SOURCE_DIR}"

  # Check if the repo URL is available as a remote
  REMOTE_NAME=$(git remote -v | grep -F "${REPO_URL}" | head -n 1 | awk '{print $1}')

  if [ -z "${REMOTE_NAME}" ]; then
    print_status "Repository URL not found in remotes. Adding as 'upstream'..."
    # Check if 'upstream' remote already exists
    if git remote get-url upstream &>/dev/null; then
      print_status "Remote 'upstream' exists but points to different URL. Using it anyway..."
      REMOTE_NAME="upstream"
    else
      git remote add upstream "${REPO_URL}"
      REMOTE_NAME="upstream"
      print_status "Remote 'upstream' added"
    fi
  else
    print_status "Found repository URL in remote: ${REMOTE_NAME}"
  fi

  # Fetch latest changes
  print_status "Fetching latest changes from ${REMOTE_NAME}..."
  git fetch "${REMOTE_NAME}"

  # Get the default branch
  DEFAULT_BRANCH=$(git remote show "${REMOTE_NAME}" | grep 'HEAD branch' | cut -d' ' -f5)
  if [ -z "${DEFAULT_BRANCH}" ]; then
    DEFAULT_BRANCH="main"
    print_warning "Could not determine default branch, using 'main'"
  fi

  print_status "Checking out default branch: ${DEFAULT_BRANCH}"
  git checkout "${DEFAULT_BRANCH}" || git checkout -b "${DEFAULT_BRANCH}" "${REMOTE_NAME}/${DEFAULT_BRANCH}"

  # Pull latest changes
  print_status "Pulling latest changes..."
  git pull "${REMOTE_NAME}" "${DEFAULT_BRANCH}"

  print_status "Repository updated successfully"
fi

# Change to source directory
cd "${SOURCE_DIR}"

# Step 2: Verify Xcode build tools
print_status "Verifying Xcode command line tools..."

if ! command -v xcodebuild &>/dev/null; then
  print_warning "xcodebuild not found. Installing Xcode command line tools..."
  xcode-select --install

  # Wait for installation to complete
  echo "Please complete the Xcode command line tools installation in the dialog that appeared."
  echo "Press Enter when installation is complete..."
  read -r

  # Verify installation
  if ! command -v xcodebuild &>/dev/null; then
    print_error "xcodebuild still not available after installation attempt"
    exit 1
  fi
fi

print_status "Xcode command line tools are available"
xcodebuild -version

# Step 3: Build the application
print_status "Building application..."

# Clean previous builds
BUILD_DIR="${SOURCE_DIR}/build"
rm -rf "${BUILD_DIR}"

# Build the application
if ! xcodebuild \
  -project easy-move-resize.xcodeproj \
  -scheme easy-move-resize \
  -configuration Release \
  -derivedDataPath "${BUILD_DIR}" \
  clean build; then
  print_error "Build failed"
  exit 1
fi

print_status "Build completed successfully"

# Locate the built application
APP_PATH="${BUILD_DIR}/Build/Products/Release/${APP_NAME}.app"

if [ ! -d "${APP_PATH}" ]; then
  print_error "Built application not found at: ${APP_PATH}"
  exit 1
fi

print_status "Application built at: ${APP_PATH}"

# Step 4: Check for codesigning certificate
print_status "Checking for codesigning certificate..."

# Check if a valid codesigning identity exists
if security find-identity -v -p codesigning /Library/Keychains/System.keychain 2>/dev/null | grep -q "${CERT_NAME}"; then
  print_status "Found existing certificate: ${CERT_NAME}"
else
  print_status "No suitable certificate found. Creating self-signed certificate..."

  # Remove any existing incomplete certificate with the same name
  sudo security delete-certificate -c "${CERT_NAME}" /Library/Keychains/System.keychain 2>/dev/null || true

  # Create temporary directory for certificate files
  TEMP_CERT_DIR=$(mktemp -d)
  trap 'rm -rf "${TEMP_CERT_DIR}"' EXIT

  PRIVATE_KEY="${TEMP_CERT_DIR}/private.key"
  CERTIFICATE="${TEMP_CERT_DIR}/certificate.crt"
  P12_FILE="${TEMP_CERT_DIR}/certificate.p12"
  P12_PASSWORD="TempPass123"
  CONFIG_FILE="${TEMP_CERT_DIR}/openssl.cnf"

  print_status "Generating private key..."
  openssl genrsa -out "${PRIVATE_KEY}" 2048

  print_status "Creating certificate configuration..."
  cat >"${CONFIG_FILE}" <<EOF
[req]
distinguished_name = req_distinguished_name
x509_extensions = v3_req
prompt = no

[req_distinguished_name]
CN = ${CERT_NAME}
O = Self-Signed
C = US

[v3_req]
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
basicConstraints = critical,CA:false
subjectKeyIdentifier = hash
EOF

  print_status "Creating self-signed certificate..."
  openssl req -new -x509 -key "${PRIVATE_KEY}" -out "${CERTIFICATE}" -days 3650 \
    -config "${CONFIG_FILE}"

  print_status "Creating PKCS12 archive..."
  openssl pkcs12 -export \
    -inkey "${PRIVATE_KEY}" \
    -in "${CERTIFICATE}" \
    -out "${P12_FILE}" \
    -name "${CERT_NAME}" \
    -passout "pass:${P12_PASSWORD}" \
    -legacy

  print_status "Importing certificate into keychain..."
  sudo security import "${P12_FILE}" \
    -k /Library/Keychains/System.keychain \
    -P "${P12_PASSWORD}" \
    -T /usr/bin/codesign \
    -T /usr/bin/security \
    -A

  print_status "Certificate imported successfully"

  # Allow codesign to access the private key without prompting
  sudo security set-key-partition-list -S apple-tool:,apple: -s -k "" /Library/Keychains/System.keychain 2>/dev/null || true

  # Trust the certificate for code signing
  print_status "Setting certificate trust for code signing..."
  sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain "${CERTIFICATE}" 2>/dev/null || true
fi

# Step 5: Sign the application
print_status "Codesigning application..."

if ! codesign --force --deep --sign "${CERT_NAME}" "${APP_PATH}"; then
  print_error "Codesigning failed"
  exit 1
fi

print_status "Application signed successfully"

# Verify signature
print_status "Verifying signature..."

if codesign --verify --deep --verbose=2 "${APP_PATH}" 2>&1; then
  print_status "Signature verified successfully"
else
  print_warning "Signature verification reported issues, but signing may still be functional"
fi

# Remove quarantine attribute if present
print_status "Removing quarantine attribute if present..."
xattr -dr com.apple.quarantine "${APP_PATH}" 2>/dev/null || true

# Step 6: Prompt to install application
echo ""
echo -e "${BLUE}Would you like to install the application to /Applications? [y/N]${NC}"
read -r INSTALL_RESPONSE

INSTALLED=false
if [[ ${INSTALL_RESPONSE} =~ ^[Yy]$ ]]; then
  print_status "Installing application to /Applications..."
  if sudo cp -R "${APP_PATH}" /Applications/; then
    xattr -dr com.apple.quarantine "/Applications/${APP_NAME}.app" 2>/dev/null || true
    print_status "Application installed successfully to /Applications/"
    INSTALLED=true
  else
    print_error "Failed to install application to /Applications"
    print_warning "You can manually copy it later"
  fi
fi

# Final summary
echo ""
echo -e "${GREEN}================================================${NC}"
echo -e "${GREEN}Build and Codesign Complete!${NC}"
echo -e "${GREEN}================================================${NC}"
echo ""
echo -e "${GREEN}Application Location:${NC}"
echo -e "  ${APP_PATH}"
echo ""

if [ "${INSTALLED}" = true ]; then
  echo -e "${GREEN}Status:${NC} Application installed as:"
  echo -e "  /Applications/${APP_NAME}.app"
  echo ""
  echo -e "${GREEN}Next Steps:${NC}"
  echo -e "  1. Run the application from /Applications or Spotlight"
  echo ""
else
  echo -e "${GREEN}Next Steps:${NC}"
  echo -e "  1. Copy the application to /Applications:"
  echo -e "     sudo cp -R \"${APP_PATH}\" /Applications/"
  echo -e "  2. Run the application from /Applications or Spotlight"
  echo ""
fi

echo -e "${YELLOW}Note:${NC} Since this is self-signed, macOS may still show a warning on first launch."
echo -e "      Right-click the app and select 'Open' to bypass the warning."
echo ""

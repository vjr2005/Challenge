#!/bin/zsh

cd "$(dirname "$0")/.." || exit 1

# Check if brew is installed
if command -v brew >/dev/null 2>&1; then
    echo "brew is already installed."
else
    echo "Installing brew..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi

# Check if mise is installed
if command -v mise >/dev/null 2>&1; then
    echo "mise is already installed."
else
    echo "Installing mise..."
    brew install mise
fi

# Check the selected Xcode version (non-blocking: Tuist enforces it at generation time)
REQUIRED_XCODE="27.3"
CURRENT_XCODE=$(xcodebuild -version 2>/dev/null | head -n 1 | awk '{print $2}')
if [ -z "$CURRENT_XCODE" ]; then
    echo "Warning: Xcode $REQUIRED_XCODE or later is required but no Xcode is selected (check xcode-select)."
elif [ "$(printf '%s\n%s\n' "$REQUIRED_XCODE" "$CURRENT_XCODE" | sort -V | head -n 1)" != "$REQUIRED_XCODE" ]; then
    echo "Warning: Xcode $REQUIRED_XCODE or later is required (found $CURRENT_XCODE). Project generation will fail until you select it."
else
    echo "Xcode $CURRENT_XCODE detected."
fi

echo "Trusting mise config files..."
mise trust .

echo "Installing tools from .mise.toml..."
mise install

echo "Setup complete."

#!/bin/sh
# SenseDive writes connect.sh when it opens, so this finds the app wherever it is.
exec /bin/sh "$HOME/Library/Application Support/SenseDive/connect.sh" --mcp

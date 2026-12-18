#!/bin/bash
# Sync appVersion in lib/constants/version.dart from pubspec.yaml.
# Only the appVersion line is touched — version.dart also holds the
# NeonbellVersion class and must never be overwritten wholesale.
version=$(grep '^version:' pubspec.yaml | awk -F'[ +]' '{print $2}' | tr -d "'")
sed -i "s/^const appVersion = '.*';/const appVersion = '$version';/" lib/constants/version.dart
echo "appVersion synced to $version"

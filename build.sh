#!/bin/bash
cd "$(dirname "$0")"
echo "Building GitHubSummary..."
swiftc GitHubSummary.swift -o GitHubSummary -framework Cocoa -O
echo "Done! Run with: ./GitHubSummary"

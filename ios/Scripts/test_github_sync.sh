#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
swift ios/Scripts/test_restoration_flow.swift
make swift-test

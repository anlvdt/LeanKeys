// Force-included (-include) into the VikeyEngine target by Package.swift; vendor/vikey stays untouched.
//
// Vikey's BigramData.h is the auto-switch tie-break table: 2.5 MB per architecture slice (link map,
// docs/performance/2026-12-07-linkmap-vikey-data.md). Every reader (asBigramVote, asNextPairVote via
// asShouldRestoreToEnglishCore and vAutoSwitchCheckEnglishWord) returns before reading unless asEnabled(),
// that is vAutoSwitchByTyping, and LeanKeys always sets that to 0 (VikeyEngine.applyOptions). Defining the
// header's include guard first makes Engine.cpp skip the real table and see this empty one instead: a lookup
// finds nothing (count 0), which is what an unknown pair gives anyway.
//
// Vikey's own tests (vendor/vikey check.sh) build Engine.cpp without this file and keep the full table.
#ifdef __cplusplus
#ifndef BigramData_h
#define BigramData_h
static const char kBigramKeys[] = "";
static const unsigned int kBigramOffsets[1] = {0};
static const unsigned char kBigramLogCounts[1] = {0};
static const int kBigramCount = 0;
#endif
#endif

#!/usr/bin/env node
// Patch exactly one 14-byte expression in the portable app.asar so the
// packaged build honors OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION=1.
//
//   (L.isPackaged||process.env.OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION!==`1`)
//   (false&&false||process.env.OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION!==`1`)
//
// The replacement is the same length, so the asar header, offsets and file size
// are unchanged. Only the copied portable asar is patched; the extracted
// official asar is never modified.
//
// Usage:
//   node patch-asar.js <app.asar>          patch in place
//   node patch-asar.js <app.asar> --check  report PATCHED/UNPATCHED
const fs = require("fs");
const crypto = require("crypto");

const file = process.argv[2];
const checkOnly = process.argv.includes("--check");
if (!file) {
  console.error("usage: node patch-asar.js <app.asar> [--check]");
  process.exit(2);
}

const OFFICIAL = Buffer.from(
  "(L.isPackaged||process.env.OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION!==`1`)",
  "ascii",
);
const PATCHED = Buffer.from(
  "(false&&false||process.env.OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION!==`1`)",
  "ascii",
);
const FROM = Buffer.from("L.isPackaged||", "ascii");
const TO = Buffer.from("false&&false||", "ascii");

if (FROM.length !== 14 || TO.length !== 14) {
  console.error("internal error: replacement is not 14 bytes");
  process.exit(2);
}

const buffer = fs.readFileSync(file);
const hash = (data) => crypto.createHash("sha256").update(data).digest("hex");

function occurrences(haystack, needle) {
  const offsets = [];
  let from = 0;
  while (from <= haystack.length - needle.length) {
    const index = haystack.indexOf(needle, from);
    if (index < 0) break;
    offsets.push(index);
    from = index + 1;
  }
  return offsets;
}

const officialHits = occurrences(buffer, OFFICIAL);
const patchedHits = occurrences(buffer, PATCHED);
const before = hash(buffer);

if (officialHits.length === 0 && patchedHits.length === 1) {
  console.log(`PATCHED ${hash(buffer)} size=${buffer.length}`);
  process.exit(0);
}

if (officialHits.length === 1 && patchedHits.length === 0) {
  if (checkOnly) {
    console.log(`UNPATCHED ${before} size=${buffer.length}`);
    process.exit(1);
  }
  const offset = officialHits[0] + 1; // skip the leading "("
  if (buffer.compare(FROM, 0, FROM.length, offset, offset + FROM.length) !== 0) {
    console.error("error: unexpected bytes at the patch offset");
    process.exit(1);
  }
  const output = Buffer.from(buffer);
  TO.copy(output, offset);
  if (output.length !== buffer.length) {
    console.error("error: patched size changed");
    process.exit(1);
  }
  fs.writeFileSync(file, output);
  console.log(`PATCHED before=${before} after=${hash(output)} size=${output.length}`);
  process.exit(0);
}

console.error(
  `error: expected exactly one official or patched occurrence, found official=${officialHits.length} patched=${patchedHits.length}`,
);
process.exit(1);

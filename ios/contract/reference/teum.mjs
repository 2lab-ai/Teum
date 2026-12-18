#!/usr/bin/env node
// Teum backup format — reference implementation, written from .prd/03-backup-contract.md §3
// (not from the Swift code). Node.js built-ins only: anyone with the seed words can read
// their notes from a backup repository clone without the app.
//
//   node teum.mjs decrypt --seed-file <file-with-20-words> <backup-repo-dir>
//       → one JSON line per note: {"path","id","date","text"}
//   node teum.mjs vectors            → print the golden vectors (deterministic inputs)
//   node teum.mjs vectors --check    → recompute and compare with contract/vectors/backup.json
//   node teum.mjs vectors --write    → rewrite that file
import { createCipheriv, createDecipheriv, createHash, createHmac } from "node:crypto";
import { readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import { dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const VECTORS_PATH = join(HERE, "..", "vectors", "backup.json");
const WORDLIST_PATH = join(HERE, "..", "..", "..", "shared", "resources", "bip39-english.txt");

// ---- key: PBKDF2-HMAC-SHA256 with an 8-byte big-endian block index ----
export const SALT = Buffer.from("mono-github-sync-2025", "utf8");
export const ITERATIONS = 100_000;

export function pbkdf2Index8(password, salt, iterations, keyByteCount = 32) {
  const out = [];
  let total = 0;
  for (let blockIndex = 1n; total < keyByteCount; blockIndex++) {
    const index = Buffer.alloc(8);
    index.writeBigUInt64BE(blockIndex);
    let u = createHmac("sha256", password).update(Buffer.concat([salt, index])).digest();
    const block = Buffer.from(u);
    for (let i = 1; i < iterations; i++) {
      u = createHmac("sha256", password).update(u).digest();
      for (let j = 0; j < block.length; j++) block[j] ^= u[j];
    }
    out.push(block);
    total += block.length;
  }
  return Buffer.concat(out).subarray(0, keyByteCount);
}

export function deriveKey(seedWords) {
  return pbkdf2Index8(Buffer.from(seedWords.join(" "), "utf8"), SALT, ITERATIONS, 32);
}

// ---- file body: nonce(12) || AES-256-GCM(SHA-256(payload) || payload) || tag(16), no AAD ----
export function seal(payload, key, nonce) {
  const cipher = createCipheriv("aes-256-gcm", key, nonce);
  const plain = Buffer.concat([createHash("sha256").update(payload).digest(), payload]);
  const ct = Buffer.concat([cipher.update(plain), cipher.final()]);
  return Buffer.concat([nonce, ct, cipher.getAuthTag()]);
}

export function open(file, key) {
  if (file.length < 12 + 16) throw new Error("file too short");
  const nonce = file.subarray(0, 12);
  const tag = file.subarray(file.length - 16);
  const ct = file.subarray(12, file.length - 16);
  const decipher = createDecipheriv("aes-256-gcm", key, nonce);
  decipher.setAuthTag(tag);
  const plain = Buffer.concat([decipher.update(ct), decipher.final()]);
  if (plain.length < 32) throw new Error("integrity: too short");
  const payload = plain.subarray(32);
  if (!createHash("sha256").update(payload).digest().equals(plain.subarray(0, 32))) throw new Error("integrity: hash mismatch");
  return payload;
}

// ---- seed: 20 words from the BIP-39 English list, no checksum ----
export function wordList() {
  return readFileSync(WORDLIST_PATH, "utf8").split(/\r?\n/).filter(Boolean);
}
export function normalizeSeed(input) {
  return input.replace(/[A-Z]/g, c => c.toLowerCase()).split(/[\s\u0085]+/u).filter(Boolean);
}
export function isValidSeed(words, list = wordList()) {
  const set = new Set(list);
  return words.length === 20 && words.every((w) => set.has(w));
}

// ---- note payload (plaintext of notes/YYYY/MM/<id>.enc) ----
export function readNotePayload(payload) {
  const doc = JSON.parse(payload.toString("utf8"));
  if (typeof doc.version !== "string") throw new Error("payload without version");
  return (doc.notes ?? []).map((n) => ({ id: n.id, date: n.date, text: n.text }));
}

// ---- golden vectors ----
function vectors() {
  const list = wordList();
  const seedA = list.slice(0, 20); // abandon … (not secret)
  const seedB = list.slice(2028, 2048); // … zoo
  const keyA = deriveKey(seedA);
  const keyB = deriveKey(seedB);
  const nonce = (n) => Buffer.from(Array.from({ length: 12 }, (_, i) => (i + n) & 0xff));
  const notePayload = Buffer.from(
    JSON.stringify({
      ddays: [], hasAudioContent: false, hasMediaContent: false, version: "2.0",
      timestamp: "2026-11-14T03:00:00.000Z",
      notes: [{ id: "0F8FAD5B-D9CB-469F-A165-70867728950E", date: "2026-03-01T05:30:00.000Z", text: "오늘 가장 중요한 한 가지 🎯", charCount: 16 }],
    }, null, 2),
    "utf8",
  );
  const envelopeCase = (name, key, keyName, n, payload) => ({
    name, key: keyName, nonceHex: nonce(n).toString("hex"),
    payloadHex: payload.toString("hex"), fileHex: seal(payload, key, nonce(n)).toString("hex"),
  });
  return {
    format: "teum-backup",
    spec: ".prd/03-backup-contract.md §3",
    wordList: { count: list.length, sha256: createHash("sha256").update(readFileSync(WORDLIST_PATH)).digest("hex") },
    pbkdf2Index8: [
      { passwordUtf8: "password", saltUtf8: "salt", iterations: 1, keyByteCount: 32,
        outputHex: pbkdf2Index8(Buffer.from("password"), Buffer.from("salt"), 1, 32).toString("hex") },
      { passwordUtf8: "password", saltUtf8: "salt", iterations: 2, keyByteCount: 64,
        outputHex: pbkdf2Index8(Buffer.from("password"), Buffer.from("salt"), 2, 64).toString("hex") },
    ],
    keys: {
      A: { seedWords: seedA, sha256: createHash("sha256").update(keyA).digest("hex") },
      B: { seedWords: seedB, sha256: createHash("sha256").update(keyB).digest("hex") },
    },
    envelopes: [
      envelopeCase("empty payload", keyA, "A", 0, Buffer.alloc(0)),
      envelopeCase("ascii", keyA, "A", 1, Buffer.from("hello teum", "utf8")),
      envelopeCase("note payload", keyB, "B", 2, notePayload),
    ],
    notePayload: {
      payloadHex: notePayload.toString("hex"),
      notes: [{ id: "0F8FAD5B-D9CB-469F-A165-70867728950E", date: "2026-03-01T05:30:00.000Z", text: "오늘 가장 중요한 한 가지 🎯" }],
    },
    seeds: {
      valid: [seedA, seedB],
      invalid: [seedA.slice(0, 19), [...seedA, "zoo"], [...seedA.slice(0, 19), "teum"], list.slice(0, 24)],
    },
  };
}

function* walk(dir) {
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) yield* walk(p);
    else yield p;
  }
}

function main(argv) {
  const [cmd, ...rest] = argv;
  if (cmd === "vectors") {
    const v = vectors();
    const text = JSON.stringify(v, null, 2) + "\n";
    if (rest.includes("--write")) return writeFileSync(VECTORS_PATH, text);
    if (rest.includes("--check")) {
      const ok = readFileSync(VECTORS_PATH, "utf8") === text;
      console.log(ok ? "vectors OK" : "vectors DIFFER");
      process.exit(ok ? 0 : 1);
    }
    return process.stdout.write(text);
  }
  if (cmd === "decrypt") {
    const i = rest.indexOf("--seed-file");
    if (i < 0 || !rest[i + 2]) throw new Error("usage: decrypt --seed-file <file> <backup-repo-dir>");
    const words = normalizeSeed(readFileSync(rest[i + 1], "utf8"));
    if (!isValidSeed(words)) throw new Error("seed must be 20 words from the BIP-39 English list");
    const key = deriveKey(words);
    const repo = rest[i + 2];
    for (const p of walk(join(repo, "notes"))) {
      if (!p.endsWith(".enc")) continue;
      for (const note of readNotePayload(open(readFileSync(p), key))) {
        console.log(JSON.stringify({ path: relative(repo, p), ...note }));
      }
    }
    return;
  }
  console.error("usage: teum.mjs vectors [--check|--write] | decrypt --seed-file <file> <backup-repo-dir>");
  process.exit(2);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) main(process.argv.slice(2));

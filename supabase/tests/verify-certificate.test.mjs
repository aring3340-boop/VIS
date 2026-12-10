import assert from "node:assert/strict";
import test from "node:test";

import { normalizeCertificateCode } from "../functions/verify-certificate/certificate-code.mjs";

test("normalizes legacy and 128-bit certificate codes", () => {
  assert.equal(normalizeCertificateCode(" vis-a1b2c3 "), "VIS-A1B2C3");
  assert.equal(normalizeCertificateCode(`vis-${"a".repeat(32)}`), `VIS-${"A".repeat(32)}`);
});

test("rejects malformed certificate codes and non-string values", () => {
  assert.equal(normalizeCertificateCode("VIS-12345"), null);
  assert.equal(normalizeCertificateCode(`VIS-${"G".repeat(32)}`), null);
  assert.equal(normalizeCertificateCode(`VIS-${"A".repeat(33)}`), null);
  assert.equal(normalizeCertificateCode(null), null);
});

/** @param {unknown} value @returns {string | null} */
export function normalizeCertificateCode(value) {
  if (typeof value !== "string" || value.length > 36) return null;
  const code = value.trim().toUpperCase();
  return /^VIS-(?:[A-Z0-9]{6}|[A-F0-9]{32})$/.test(code) ? code : null;
}

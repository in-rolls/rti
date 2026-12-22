"use strict";
// Builds a printable postal letter from the issued letter of one application.
// The filer's details are kept in this browser's local storage, one set per assistant code
// (RA1 to RA4), so each letter opens with its own filer's details; they never leave the browser.
const id = new URLSearchParams(location.search).get("id") || "";
const fields = ["name", "email", "date", "address", "office_address", "fee", "instrument", "instrument_no"];
const remembered = ["name", "email", "address"];
const input = Object.fromEntries(fields.map(field => [field, document.getElementById(field)]));
const output = document.getElementById("letter");
const addressConfirmed = document.getElementById("address_confirmed");
const feeConfirmed = document.getElementById("fee_confirmed");
const printButton = document.getElementById("print");
const copyButton = document.getElementById("copy");
const status = document.getElementById("export_status");
const blank = "____________";

function load(name) {
  return fetch(`data/${name}.json`).then(response => {
    if (!response.ok) throw new Error(`Could not load ${name}`);
    return response.json();
  });
}
function text(path) {
  return fetch(path).then(response => {
    if (!response.ok) throw new Error("Could not load the issued letter");
    return response.text();
  });
}
let assistant = "";
function stored(key) {
  try { return localStorage.getItem(`rti-filer-${assistant}-${key}`) || ""; } catch (error) { return ""; }
}
function store(key, value) {
  try { localStorage.setItem(`rti-filer-${assistant}-${key}`, value); } catch (error) { /* storage unavailable */ }
}
function value(field) {
  return input[field].value.trim() || blank;
}

Promise.all(["assignments", "instruments", "addresses"].map(load)).then(([assignments, instruments, addresses]) => {
  const record = assignments.find(row => row.application_id === id);
  if (!record) throw new Error(`No application ${id || "given"}`);
  document.getElementById("title").textContent = `Postal letter · ${record.application_id} · ${record.office_name}`;
  document.title = `${record.application_id} · Postal letter`;
  const address = (addresses.find(row => row.application_id === id) || {}).pio_address || "";
  input.office_address.value = address;
  if (!address) {
    const notice = document.getElementById("notice");
    notice.textContent = "This state's portal does not publish the office's postal address. Find it on the office or district website, check it, and type it in the office address box.";
    notice.hidden = false;
  }
  assistant = record.assigned_ra;
  document.getElementById("filer").textContent = `Filer: ${assistant}. Details typed here are saved for every ${assistant} letter on this device.`;
  for (const field of remembered) input[field].value = stored(field);
  const issued = record.state_code === "TN"
    ? `batches/${encodeURIComponent(record.batch_id)}/applications/${encodeURIComponent(record.assigned_ra)}/${encodeURIComponent(record.application_id)}.txt`
    : (instruments.find(item => item.batch_id === record.batch_id && item.template_version === record.template_version
      && item.treatment === record.treatment) || {}).path;
  if (!issued) throw new Error("No issued letter for this application");
  return text(issued).then(body => ({record, body}));
}).then(({record, body}) => {
  // The issued letter's own "To:" block is replaced by the full postal address.
  // Short (150-word) letters carry neither a subject nor the filer's details, which a posted letter needs.
  const start = body.search(/^Subject:/m);
  let letter = start >= 0 ? body.slice(start) : body;
  if (start < 0) letter = `Subject: Application under Section 6(1) of the Right to Information Act, 2005\n\n${letter}`;
  if (!/\[(?:FILER|RA\d) NAME\]/.test(letter)) {
    letter = `${letter.trimEnd()}\n\nName: [FILER NAME]\nAddress: [FILER POSTAL ADDRESS]\nEmail: [FILER EMAIL]\nDate: [DATE OF FILING]`;
  }
  // Strip exactly one known online fee clause. Never alter the issued files
  // or export an unknown instrument that may still claim payment.
  const feeClause = / The application fee of Rs\. 10 has been paid(?:;\s+proof is enclosed\/submitted with this application| \(proof enclosed\))\.|,(?: the)? Rs\. 10 fee (?:is )?paid(?=\.)/g;
  if ((letter.match(feeClause) || []).length !== 1) {
    throw new Error("Unrecognized issued fee wording; postal export disabled");
  }
  letter = letter.replace(feeClause, "");
  function render() {
    for (const field of remembered) store(field, input[field].value);
    const office = input.office_address.value.trim();
    const fee = input.fee.value.trim();
    const method = input.instrument.value.trim();
    const reference = input.instrument_no.value.trim();
    const amount = /^(0|[1-9][0-9]*)$/.test(fee) ? Number(fee) : NaN;
    const blockers = [];
    if (!office || !addressConfirmed.checked) blockers.push("verify the office address");
    if (!Number.isSafeInteger(amount) || !feeConfirmed.checked) blockers.push("confirm the applicable fee");
    if (amount > 0 && (!method || !reference)) blockers.push("enter the payment method and proof details");
    const ready = blockers.length === 0;
    printButton.disabled = copyButton.disabled = !ready;
    status.textContent = ready ? "Ready to export." : `Before exporting: ${blockers.join("; ")}.`;
    const filled = letter
      .replace(/\[(?:FILER|RA\d) NAME\]/g, value("name"))
      .replace(/\[(?:FILER|RA\d) EMAIL\]/g, value("email"))
      .replace(/\[(?:FILER|RA\d) POSTAL ADDRESS\]/g, value("address").replace(/\s*\n\s*/g, ", "))
      .replace(/\[DATE OF FILING\]/g, value("date"))
      .trimEnd();
    output.textContent = [
      ...(ready ? [] : ["DRAFT — NOT READY TO MAIL", ""]),
      "To,",
      "The Public Information Officer,",
      `${record.office_name},`,
      office || "[OFFICE POSTAL ADDRESS]",
      `${record.state}.`,
      "",
      filled,
      "",
      ...(ready && amount > 0 ? [`Fee enclosed: Rs. ${amount} by ${method} (${reference}).`, ""] : []),
      "Signature:",
      "",
      `(${record.application_id})`
    ].join("\n");
    return ready;
  }
  for (const field of fields) {
    input[field].addEventListener("input", () => {
      if (field === "office_address") addressConfirmed.checked = false;
      if (["fee", "instrument", "instrument_no"].includes(field)) feeConfirmed.checked = false;
      render();
    });
  }
  addressConfirmed.addEventListener("change", render);
  feeConfirmed.addEventListener("change", render);
  printButton.addEventListener("click", () => { if (render()) window.print(); });
  copyButton.addEventListener("click", async () => {
    if (!render()) return;
    try {
      await navigator.clipboard.writeText(output.textContent);
      status.textContent = "Letter copied.";
    } catch (error) {
      status.textContent = "Could not copy the letter. Try Print letter instead.";
    }
  });
  window.addEventListener("beforeprint", render);
  render();
}).catch(error => {
  printButton.disabled = copyButton.disabled = true;
  output.textContent = `DRAFT — NOT READY TO MAIL\n\nUnable to build the letter: ${error.message}.`;
  status.textContent = "Postal export unavailable.";
});

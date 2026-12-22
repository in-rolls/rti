"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");

const root = path.resolve(__dirname, "../..");
const read = file => fs.readFileSync(path.join(root, file), "utf8");
const script = read("site/letter.js");
const html = read("site/letter.html");
const fixtures = "data/reference/batches";
const catalog = read("config/instruments.csv").trim().split("\n").slice(1)
  .map(line => line.split(","));
const tnDir = "b2026q3_02/applications/RA1";


async function viewer(body, batch, version, arm, address = "Office, Markook", tnIssued = "TN-026.txt") {
  const parts = new Map();
  const byId = key => {
    if (!parts.has(key)) {
      const tag = html.match(new RegExp('<[^>]+id="' + key + '"[^>]*>'))?.[0];
      assert.ok(tag, "missing HTML element " + key);
      const events = new Map();
      parts.set(key, {
        value: tag.match(/\bvalue="([^"]*)"/)?.[1] ?? "",
        checked: false, disabled: /\bdisabled\b/.test(tag), textContent: "",
        addEventListener(event, fn) { events.set(event, fn); },
        fire(event) { return events.get(event)?.(); }
      });
    }
    return parts.get(key);
  };
  const tn = batch === "b2026q3_02";
  const id = tn ? tnIssued.replace(/\.txt$/, "") : "TG-114";
  const issued = tn ? `batches/${tnDir}/${tnIssued}` : "batches/fixture.txt";
  const responses = {
    "data/assignments.json": [{
      application_id: id, assigned_ra: "RA1", state_code: tn ? "TN" : "TG",
      batch_id: batch, template_version: version, treatment: arm,
      office_name: "Fixture office", state: "Fixture state"
    }],
    "data/instruments.json": [{batch_id: batch, template_version: version, treatment: arm, path: issued}],
    "data/addresses.json": [{application_id: id, pio_address: address}],
    [issued]: body
  };
  let printed = 0;
  const copies = [];
  const windowEvents = new Map();
  vm.runInNewContext(script, {
    URLSearchParams, location: {search: "?id=" + id},
    document: {getElementById: byId}, localStorage: {getItem() {}, setItem() {}},
    fetch: async url => ({
      ok: Object.hasOwn(responses, url), json: async () => responses[url], text: async () => responses[url]
    }),
    window: {print() { printed++; }, addEventListener: (name, fn) => windowEvents.set(name, fn)},
    navigator: {clipboard: {writeText: async value => { copies.push(value); }}}
  });
  await new Promise(resolve => setImmediate(resolve));
  return {
    byId, copies, printed: () => printed, preview: () => byId("letter").textContent,
    input(key, value) { byId(key).value = value; byId(key).fire("input"); },
    confirm(key) { byId(key).checked = true; byId(key).fire("change"); },
    browserPreview() { windowEvents.get("beforeprint")(); return byId("letter").textContent; }
  };
}

for (const [batch, version, arm, file] of catalog) {
  test(`postal copies preserve issued request: ${batch} ${version} ${arm}`, async () => {
    const body = read(`${fixtures}/${file}`);
    const app = await viewer(body, batch, version, arm);
    assert.equal(app.byId("fee").value, "");
    assert.match(app.preview(), /^DRAFT/);
    assert.doesNotMatch(app.preview(), /Fee enclosed|fee of Rs\. 10|Rs\. 10 fee/);
    await app.byId("copy").fire("click");
    app.byId("print").fire("click");
    assert.equal(app.printed(), 0);
    assert.equal(app.copies.length, 0);
    app.confirm("address_confirmed");
    app.input("fee", "0");
    assert.equal(app.byId("print").disabled, true);
    app.confirm("fee_confirmed");
    await app.byId("copy").fire("click");
    assert.equal(app.copies.length, 1);
    const letter = app.copies[0];
    assert.doesNotMatch(letter, /DRAFT|Fee enclosed|fee of Rs\. 10|Rs\. 10 fee/);
    // Compare the substantive request and treatment verbatim, before the original citizenship/fee clause.
    const start = body.indexOf("Subject:");
    const beforeFee = body.slice(start < 0 ? 0 : start).split(/I am (?:an Indian|a citizen of India)/)[0];
    assert.ok(letter.includes(beforeFee.replaceAll("[FILER EMAIL]", "____________").trim()));
    assert.equal(/Rs\. 250 per day/.test(letter), /Rs\. 250 per day/.test(body));
    if (arm === "legal_salience") assert.match(letter, /Section 20/);
    app.byId("print").fire("click");
    assert.equal(app.printed(), 1);
  });
}

test("positive fee requires verified address and completed payment details", async () => {
  const [batch, version, arm, file] = catalog.find(row => row[0] === "tg2026q3_02");
  const app = await viewer(read(`${fixtures}/${file}`), batch, version, arm, "");
  app.input("fee", "5");
  app.confirm("fee_confirmed");
  assert.match(app.browserPreview(), /^DRAFT/);
  app.input("office_address", "Markook Mandal office");
  app.confirm("address_confirmed");
  assert.equal(app.byId("copy").disabled, true);
  app.input("instrument", "Indian Postal Order");
  app.input("instrument_no", "No. 123 dated 21-12-2026");
  assert.equal(app.byId("print").disabled, true);
  app.confirm("fee_confirmed");
  await app.byId("copy").fire("click");
  assert.match(app.copies[0], /Fee enclosed: Rs\. 5 by Indian Postal Order \(No\. 123 dated 21-12-2026\)\./);
  assert.equal(app.copies[0].match(/Fee enclosed/g).length, 1);
  app.input("office_address", "Different office");
  assert.equal(app.byId("print").disabled, true);
  for (const invalid of ["", "-1", "5.5", "NaN", "9007199254740993"]) {
    app.confirm("address_confirmed");
    app.input("fee", invalid);
    app.confirm("fee_confirmed");
    assert.equal(app.byId("copy").disabled, true, invalid);
  }
  app.input("fee", "5");
  app.confirm("fee_confirmed");
  app.input("instrument_no", "Changed reference");
  assert.equal(app.byId("copy").disabled, true);
});

for (const [file, legal] of [["TN-026.txt", true], ["TN-029.txt", false]]) {
  test(`actual personalized Tamil Nadu letter: ${file}`, async () => {
    const body = read(`${fixtures}/${tnDir}/${file}`);
    const app = await viewer(body, "b2026q3_02", "", "", "Fixture address", file);
    assert.match(app.preview(), /^DRAFT/);
    assert.match(app.browserPreview(), /^DRAFT/);
    app.confirm("address_confirmed");
    app.input("fee", "0");
    app.confirm("fee_confirmed");
    await app.byId("copy").fire("click");
    assert.equal(app.copies.length, 1);
    const letter = app.copies[0].replace(/\s+/g, " ");
    assert.match(letter, /I am a citizen of India\. If this application/);
    assert.match(letter, /Section 6\(3\)/);
    assert.equal(/Section 20/.test(letter), legal);
    assert.doesNotMatch(letter, /Fee enclosed|has been paid/);
  });
}

test("unknown fee clause fails closed", async () => {
  const invalid = await viewer("Unexpected payment wording.", "b2026q3_02", "", "");
  assert.match(invalid.preview(), /Unrecognized issued fee wording/);
  assert.equal(invalid.byId("copy").disabled, true);
});

import { test } from "node:test";
import assert from "node:assert/strict";
import { afterLogin, normalizeRoleCode } from "./roleCode.ts";

test("role code opens its cabinet", () => {
  assert.equal(afterLogin("/account", "MP"), "/account");
  assert.equal(afterLogin("/account", " sl "), "/account/offers");
  assert.equal(afterLogin("/account", "mrx"), "/account/mrx");
});

test("no code or unknown code keeps the default", () => {
  assert.equal(afterLogin("/account", ""), "/account");
  assert.equal(afterLogin("/account", "GD"), "/account");
});

test("explicit next wins", () => {
  assert.equal(afterLogin("/account/members", "SL"), "/account/members");
});

test("normalisation", () => {
  assert.equal(normalizeRoleCode("  mp "), "MP");
});

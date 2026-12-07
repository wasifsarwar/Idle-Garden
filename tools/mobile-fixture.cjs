// Project world positions through the real camera and measure the HUD at the test viewport.
// A separate headless Godot instance uses an isolated save directory.
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const {execFileSync} = require("node:child_process");

function mobileFixture() {
  if (process.env.GARDEN_MOBILE_FIXTURE) return JSON.parse(fs.readFileSync(process.env.GARDEN_MOBILE_FIXTURE,"utf8"));
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(),"sprout-phone-"));
  const file = path.join(scratch,"screen.json");
  try {
    execFileSync(process.env.GODOT || "godot", [
      "--headless","--path","game","--log-file",path.join(scratch,"godot.log"),
      "--script","tests/mobile_fixture.gd","--",scratch,file
    ],{timeout:45000,stdio:["ignore","pipe","pipe"]});
    return JSON.parse(fs.readFileSync(file,"utf8"));
  } finally {fs.rmSync(scratch,{recursive:true,force:true});}
}
module.exports = {mobileFixture};

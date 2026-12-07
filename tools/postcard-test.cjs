const assert = require("node:assert/strict");
const fs = require("node:fs/promises");

const {gardenControls} = require("./browser-harness.cjs");

module.exports = async function testPostcard(page, fixture) {
  const {choose, tap} = gardenControls(page, fixture);
  await choose("edit","Edit","Postcard");
  const controls = fixture.screens.postcard;
  await tap(controls["Make PNG"]);
  const preview = page.locator("#postcard-dialog[open]");
  await preview.waitFor({timeout:20000});
  const previewUrl = await page.locator("#postcard-print").getAttribute("src");
  assert.equal(await page.locator("#postcard-download").getAttribute("href"), previewUrl);
  assert.match(await page.locator("#postcard-help").textContent(), /Save Image or Save to Photos if offered/);
  const dimensions = await page.locator("#postcard-print").evaluate(async image => {
    await image.decode();
    const sample = document.createElement("canvas");
    sample.width = 64;
    sample.height = 48;
    const pen = sample.getContext("2d");
    pen.drawImage(image,0,0,64,48);
    const data = pen.getImageData(0,0,64,48).data;
    const colors = new Set();
    for (let i=0; i<data.length; i+=4) colors.add(data.slice(i,i+3).join());
    return {width:image.naturalWidth,height:image.naturalHeight,colors:colors.size};
  });
  assert.ok(dimensions.width>=300 && Math.abs(dimensions.width/dimensions.height-4/3)<.02);
  assert.ok(dimensions.colors>100,"the postcard contains the rendered garden");
  const [download] = await Promise.all([
    page.waitForEvent("download"),
    page.getByRole("link",{name:"Download PNG"}).click()
  ]);
  assert.match(download.suggestedFilename(),/^sprout-idle-garden-\d{4}-\d{2}-\d{2}\.png$/);
  const png = await fs.readFile(await download.path());
  assert.equal(png.subarray(0,8).toString("hex"),"89504e470d0a1a0a");
  assert.equal(png.readUInt32BE(16),dimensions.width);
  assert.equal(png.readUInt32BE(20),dimensions.height);
  await page.getByRole("button",{name:"Back to framing"}).click();
  await preview.waitFor({state:"hidden"});
  await page.waitForFunction(() => document.activeElement?.id === "canvas"
    && !document.getElementById("postcard-print").hasAttribute("src")
    && !document.getElementById("postcard-download").hasAttribute("href"));
  assert.equal(await page.evaluate(async url => {
    try { await fetch(url); return true; } catch { return false; }
  }, previewUrl), false, "closing the preview releases its image URL");
  await tap(controls.Back);
  await tap(fixture.screens.opening.Save);
  await page.locator("#account-dialog[open]").waitFor({timeout:15000});
  await page.locator("#account-close").click();
  console.log("The Edit menu framed and downloaded a real garden PNG, then restored playable controls.");
};

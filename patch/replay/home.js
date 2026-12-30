// Run the actual Home script with deterministic local script deliveries.
// A standalone Firefox runtime can use the driver without the full package.
function driver() {
    try { return require.resolve("playwright"); }
    catch (error) {
        if (!process.env.FIREFOX || error.code !== "MODULE_NOT_FOUND") throw error;
        return require.resolve("playwright-core");
    }
}
const { firefox } = require(driver());
const path = require("node:path");
const fs = require("node:fs");
const assert = require("node:assert/strict");

async function test(page) {
    const html = fs.readFileSync(path.join(__dirname, "../../insurgency/html/news_home.html"), "utf8");
    const errors = [];
    page.on("pageerror", error => errors.push(error.message));
    await page.route("**/*", route => route.abort());
    await page.setContent(html.replace('<script src="menu_servers.js"></script>', `<script>
        window.timers = [];
        window.setInterval = (callback, delay) => timers.push({callback, delay});
        window.pending = {};
        document.body.appendChild = function (script) {
            pending[script.src.split("?")[0]] = script;
            return script;
        };
    </script>`));
    const result = await page.evaluate(() => {
        const el = id => document.getElementById(id);
        const check = (ok, message) => { if (!ok) throw Error(message); };
        const seen = new MutationObserver(() => {});
        seen.observe(el("app"), {attributes: true, childList: true, subtree: true, characterData: true});
        const sample = () => seen.takeRecords().length;
        let newsReads = 0;
        function poll(fail = "") {
            for (const timer of timers) timer.callback();
            const scripts = Object.keys(pending).sort();
            check(scripts.join() === "announcements_rev.js,menu_filter.js,menu_servers.js,update_status.js", "paths");
            for (const name of scripts) {
                const script = pending[name];
                delete pending[name];
                if (name === fail) script.onerror();
                else script.onload();
            }
            if (pending["announcements.js"]) {
                const news = pending["announcements.js"];
                delete pending["announcements.js"];
                ++newsReads;
                if (fail === "announcements.js") news.onerror();
                else news.onload();
            }
        }
        check(timers.length === 4 && timers.every(t => t.delay === 500), "poll intervals");
        window.MENU_FILTER = "both";
        window.PATCH_LABEL = "Test";
        window.ANNOUNCEMENTS_RAW = JSON.stringify({posts: [{label: "A", text: "First"}]});
        poll("announcements_rev.js");
        check(el("news-list").textContent.includes("First"), "legacy news cache");
        sample();
        poll();
        const waiting = sample();
        check(el("rows").style.bottom === "0px", "waiting list height");
        window.MENU_LIVE = window.MENU_DONE = true;
        window.MENU_SERVERS = [["192.0.2.1", 27015, 2, 32, 10, 0, "Example", "map", "push", 0]];
        poll();
        el("rows").firstChild.click();
        check(el("join-go").getAttribute("href") === "connect://192.0.2.1:27015", "join");
        check(el("join-fav").getAttribute("href") === "fav://192.0.2.1:27015", "favorite");
        sample();
        const start = performance.now();
        for (let i = 0; i < 100; ++i) poll();
        const elapsed = performance.now() - start;
        const stable = sample();
        check(newsReads === 1, "unchanged news cache should only load once");
        check(el("join").style.display === "block", "selection");
        const first = el("rows").firstChild;
        const other = ["192.0.2.2", 27015, 1, 32, 20, 0, "Other", "map", "push", 0];
        window.MENU_SERVERS.push(other);
        poll();
        check(first === el("rows").firstChild && first.className === "row on", "preserve selection");
        const second = el("rows").lastChild;
        window.MENU_SERVERS[0][4] = 40;
        poll();
        check(second === el("rows").firstChild && el("rows").lastChild.className === "row on", "reorder");
        window.MENU_SERVERS[0][9] = 1;
        poll();
        check(el("join-fav").getAttribute("href") === "unfav://192.0.2.1:27015", "favorite changed");
        window.MENU_SERVERS = [other];
        poll();
        check(el("join").style.display === "none" && second === el("rows").firstChild, "remove selected");
        second.click();
        check(el("join-name").textContent === "Other", "reused handler");
        for (const [state, label, enabled] of [
            ["busy", "Updating", false], ["same", "Up to date", false],
            ["queued", "Exit game to update", false], ["helper", "Check InsFix.exe", true],
            ["ready", "Restart to take effect", false], ["fail", "Failed", true],
            ["limited", "Retry prerelease", true], ["down", "Unreachable", false], ["idle", "Update", true]
        ]) {
            window.UPDATE_STATE = state;
            poll();
            const btn = el("btn-update");
            check(btn.textContent === label, state);
            check(btn.getAttribute("href") === (enabled ? "update://check" : null), "update link");
            check((el("ver").style.display === "none") === ["same", "down"].includes(state), "version");
        }
        window.INSTALLED_LABEL = window.PATCH_LABEL = "1.0.1";
        window.UPDATE_TRACK = "Prerelease";
        window.UPDATE_STATE = "no_preview";
        poll();
        check(el("btn-update").textContent === "No prereleases available", "empty feed");
        check(!el("btn-update").hasAttribute("href"), "empty feed disabled");
        check(el("ver").textContent === "Installed 1.0.1", "installed stable");
        window.UPDATE_STATE = "limited";
        poll();
        check(el("btn-update").getAttribute("href") === "update://check", "retry enabled");
        check(el("ver").textContent === "Installed 1.0.1", "retry label");
        window.UPDATE_STATE = "idle";
        window.PATCH_LABEL = "1.0.2";
        poll();
        check(el("ver").textContent === "Release · 1.0.2", "stable offer on preview track");
        window.INSTALLED_LABEL = window.PATCH_LABEL = "1.1-pre.1";
        window.UPDATE_TRACK = "Release";
        window.UPDATE_STATE = "same";
        poll();
        check(el("btn-update").textContent === "Awaiting release", "opted out");
        check(el("ver").textContent === "Installed 1.1-pre.1", "installed prerelease");
        window.UPDATE_TRACK = "Prerelease";
        window.UPDATE_STATE = "idle";
        window.PATCH_LABEL = "1.1-pre.2";
        poll();
        check(el("ver").textContent === "Prerelease · 1.1-pre.2", "offered prerelease");
        check(el("ver").title.includes("1.1-pre.1"), "installed label");
        el("btn-filter").onclick();
        poll();
        check(el("join").style.display === "none" && el("empty"), "pending filter");
        window.MENU_FILTER = "coop";
        poll();
        check(el("btn-filter").getAttribute("href") === "filt://pvp", "filter ack");
        window.ANNOUNCEMENTS_REV = "1";
        window.ANNOUNCEMENTS_RAW = "{";
        poll();
        check(el("news-list").textContent.includes("No announcements"), "invalid news");
        window.ANNOUNCEMENTS_REV = "2";
        poll("announcements.js");
        window.ANNOUNCEMENTS_RAW = JSON.stringify({posts: [{text: "x".repeat(65000) + "Second"}]});
        poll();
        check(el("news-list").textContent.includes("Second"), "news recovery");
        poll();
        check(newsReads === 4, "revision change retries failed read once");
        // A favorite can fall back to an endpoint while its server is offline.
        window.MENU_SERVERS = [
            ["192.0.2.4", 27015, 0, 0, 0, 0, "", "", "", 1],
            ["192.0.2.5", 27015, 0, 8, 20, 0, "Empty", "map", "hunt", 0]
        ];
        poll();
        check(el("rows").children.length === 1, "empty favorite only");
        el("rows").firstChild.click();
        check(el("join-name").textContent.includes("192.0.2.4"), "offline favorite");
        window.MENU_SERVERS[0] = ["192.0.2.4", 27015, 0, 8, 27, 0, "Back", "map", "push", 1];
        poll();
        check(el("join-name").textContent.includes("Back"), "favorite replies across filter");
        check(el("join-fav").getAttribute("href") === "unfav://192.0.2.4:27015", "still starred");
        window.MENU_SERVERS[0][9] = 0;
        poll();
        check(el("empty") && el("join").style.display === "none", "unstar empty favorite");
        return {waiting, stable, elapsed};
    });
    assert.deepEqual(errors, []);
    console.log(result);
    assert.equal(result.waiting, 0);
    assert.equal(result.stable, 0);
    for (const width of [320, 360, 480, 481, 560, 561, 580, 900, 901, 1280]) {
        await page.setViewportSize({width, height: 470});
        await page.evaluate(() => {
            const el = id => document.getElementById(id);
            const buttons = ["tab-servers", "tab-news", "ver", "btn-reload", "btn-update"];
            const top = document.querySelector("header").getBoundingClientRect().bottom;
            for (const view of ["view-servers", "view-news"]) {
                if (parseFloat(getComputedStyle(el(view)).top) !== top)
                    throw Error(`${view} misaligned at ${innerWidth}px`);
            }
            for (const [state, message] of [
                ["no_preview", "No prereleases available"], ["limited", "Retry prerelease"],
                ["idle", "Update"], ["queued", "Exit game to update"],
                ["ready", "Restart to take effect"], ["same", "Awaiting release"]
            ]) {
                window.UPDATE_TRACK = state === "same" ? "Release" : "Prerelease";
                window.INSTALLED_LABEL = state === "same" ? "1.0.2-pre.1" : "1.0.1";
                window.PATCH_LABEL = state === "idle" ? "1".repeat(42) + "-pre.1" : window.INSTALLED_LABEL;
                window.UPDATE_STATE = state;
                for (const timer of timers) timer.callback();
                pending["update_status.js"].onload();
                if (el("btn-update").textContent !== message) throw Error("missing state " + state);
                const rects = [];
                for (const id of buttons) {
                    const node = el(id);
                    const r = node.getBoundingClientRect();
                    if (!r.width || r.left < 0 || r.right > innerWidth || r.top < 0 || r.bottom > top ||
                        (id !== "ver" && node.scrollWidth > node.clientWidth) ||
                        rects.some(b => r.left < b.right && r.right > b.left &&
                                        r.top < b.bottom && r.bottom > b.top)) {
                        throw Error(`Home header at ${innerWidth}px, ${state}, ${id}`);
                    }
                    rects.push(r);
                }
                if (state === "idle" && !el("ver").title.includes(window.PATCH_LABEL))
                    throw Error("truncated offer missing from tooltip");
            }
        });
    }
    assert.deepEqual(errors, []);
}

(async () => {
    const browser = await firefox.launch({executablePath: process.env.FIREFOX});
    try { await test(await browser.newPage()); }
    finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });

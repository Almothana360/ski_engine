/* Ski Engine Offline Documentation App (works directly on file:// with zero dependencies) */
(function () {
    "use strict";

    const root = document.body.getAttribute("data-root") || ".";
    const currentPage = document.body.getAttribute("data-page") || "";

    const NAV_SECTIONS = [
        {
            title: "Guides",
            items: [
                { id: "home",            label: "Overview",              href: "index.html" },
                { id: "getting_started", label: "Getting Started",       href: "guide/getting_started.html" },
                { id: "architecture",    label: "Scenes & Frame Loop",   href: "guide/architecture.html" },
                { id: "packaging",       label: "Shipping & Packaging",  href: "guide/packaging.html" }
            ]
        },
        {
            title: "Tutorials",
            items: [
                { id: "tut_01", label: "1. First 3D Scene",          href: "tutorials/01_first_scene.html" },
                { id: "tut_02", label: "2. Movement & Jolt Hills",   href: "tutorials/02_movement_and_physics.html" },
                { id: "tut_03", label: "3. Combat & CCD Events",     href: "tutorials/03_combat_and_events.html" },
                { id: "tut_04", label: "4. UI Overlays & Saves",     href: "tutorials/04_ui_overlays_and_saves.html" },
                { id: "tut_05", label: "5. Visuals, VFX & Audio",    href: "tutorials/05_visuals_and_audio.html" },
                { id: "tut_06", label: "6. RTS Camera & Tactical UI", href: "tutorials/06_rts_camera_and_tactical_ui.html" }
            ]
        },
        {
            title: "Lua API Reference",
            items: [
                { id: "api_index",     label: "Shared Types & Globals", href: "api/index.html" },
                { id: "api_scene",     label: "engine.scene",           href: "api/scene.html" },
                { id: "api_input",     label: "engine.input",           href: "api/input.html" },
                { id: "api_audio",     label: "engine.audio",           href: "api/audio.html" },
                { id: "api_storage",   label: "engine.storage",         href: "api/storage.html" },
                { id: "api_time",      label: "engine.time",            href: "api/time.html" },
                { id: "api_assets",    label: "engine.assets",          href: "api/assets.html" },
                { id: "api_entity",    label: "engine.entity",          href: "api/entity.html" },
                { id: "api_terrain",   label: "engine.terrain",         href: "api/terrain.html" },
                { id: "api_camera",    label: "engine.camera",          href: "api/camera.html" },
                { id: "api_physics",   label: "engine.physics",         href: "api/physics.html" },
                { id: "api_env",       label: "engine.env",             href: "api/env.html" },
                { id: "api_particles", label: "engine.particles",       href: "api/particles.html" },
                { id: "api_ui",        label: "engine.ui",              href: "api/ui.html" },
                { id: "api_tactical",  label: "engine.tactical",        href: "api/tactical.html" }
            ]
        }
    ];

    function joinRoot(rel) {
        return root === "." ? rel : root + "/" + rel;
    }

    // ---------------------------------------------------------------------------
    // Zero-Dependency Single-Pass Syntax Highlighter (Lua 5.4 & PowerShell)
    // ---------------------------------------------------------------------------
    function escHtml(s) {
        return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }

    function wrapTok(cls, text) {
        return '<span class="' + cls + '">' + escHtml(text) + "</span>";
    }

    const LUA_KEYWORDS = new Set([
        "and", "break", "do", "else", "elseif", "end", "for", "function",
        "goto", "if", "in", "local", "not", "or", "repeat", "return",
        "then", "until", "while"
    ]);

    const LUA_LITERALS = new Set(["true", "false", "nil"]);

    const LUA_BUILTINS = new Set([
        "engine", "self", "math", "string", "table", "utf8", "coroutine",
        "ipairs", "pairs", "next", "select", "tonumber", "tostring",
        "type", "require", "assert", "error", "pcall", "xpcall",
        "setmetatable", "getmetatable", "print"
    ]);

    function isIdentStart(ch) {
        return (ch >= "a" && ch <= "z") || (ch >= "A" && ch <= "Z") || ch === "_";
    }

    function isIdentChar(ch) {
        return isIdentStart(ch) || (ch >= "0" && ch <= "9");
    }

    function isDigit(ch) {
        return ch >= "0" && ch <= "9";
    }

    function highlightLua(src) {
        let out = "";
        let i = 0;
        const n = src.length;

        while (i < n) {
            const ch = src[i];

            // Comments: --[[ ... ]], ---@annotation, or -- line comment
            if (ch === "-" && src[i + 1] === "-") {
                if (src[i + 2] === "[" && src[i + 3] === "[") {
                    const end = src.indexOf("]]", i + 4);
                    const stop = end === -1 ? n : end + 2;
                    out += wrapTok("tok-cm", src.slice(i, stop));
                    i = stop;
                    continue;
                }
                const nl = src.indexOf("\n", i);
                const stop = nl === -1 ? n : nl;
                const cls = src[i + 2] === "-" ? "tok-ann" : "tok-cm";
                out += wrapTok(cls, src.slice(i, stop));
                i = stop;
                continue;
            }

            // Long bracket strings: [[ ... ]]
            if (ch === "[" && src[i + 1] === "[") {
                const end = src.indexOf("]]", i + 2);
                const stop = end === -1 ? n : end + 2;
                out += wrapTok("tok-str", src.slice(i, stop));
                i = stop;
                continue;
            }

            // Quoted strings: "..." or '...'
            if (ch === '"' || ch === "'") {
                let j = i + 1;
                while (j < n && src[j] !== ch) {
                    if (src[j] === "\\") j++;
                    j++;
                }
                if (j < n) j++;
                out += wrapTok("tok-str", src.slice(i, j));
                i = j;
                continue;
            }

            // Numbers (hex or decimal/float)
            if (isDigit(ch) || (ch === "." && isDigit(src[i + 1] || ""))) {
                let j = i;
                if (src[j] === "0" && (src[j + 1] === "x" || src[j + 1] === "X")) {
                    j += 2;
                    while (j < n && /[0-9a-fA-F]/.test(src[j])) j++;
                } else {
                    while (j < n && (isDigit(src[j]) || src[j] === ".")) j++;
                    if (j < n && (src[j] === "e" || src[j] === "E")) {
                        j++;
                        if (src[j] === "+" || src[j] === "-") j++;
                        while (j < n && isDigit(src[j])) j++;
                    }
                }
                out += wrapTok("tok-lit", src.slice(i, j));
                i = j;
                continue;
            }

            // Identifiers, keywords, builtins, and function calls
            if (isIdentStart(ch)) {
                let j = i + 1;
                while (j < n && isIdentChar(src[j])) j++;
                const word = src.slice(i, j);

                if (LUA_KEYWORDS.has(word)) {
                    out += wrapTok("tok-kw", word);
                } else if (LUA_LITERALS.has(word)) {
                    out += wrapTok("tok-lit", word);
                } else if (LUA_BUILTINS.has(word)) {
                    out += wrapTok("tok-bi", word);
                } else {
                    let k = j;
                    while (k < n && src[k] === " ") k++;
                    if (src[k] === "(") {
                        out += wrapTok("tok-fn", word);
                    } else {
                        out += escHtml(word);
                    }
                }
                i = j;
                continue;
            }

            out += escHtml(ch);
            i++;
        }

        return out;
    }

    const PS_KEYWORDS = new Set([
        "if", "else", "elseif", "foreach", "for", "while", "param",
        "return", "throw", "echo", "cmake"
    ]);

    function highlightPowerShell(src) {
        let out = "";
        let i = 0;
        const n = src.length;

        while (i < n) {
            const ch = src[i];

            // Line comment #...
            if (ch === "#") {
                const nl = src.indexOf("\n", i);
                const stop = nl === -1 ? n : nl;
                out += wrapTok("tok-cm", src.slice(i, stop));
                i = stop;
                continue;
            }

            // Quoted strings
            if (ch === '"' || ch === "'") {
                let j = i + 1;
                while (j < n && src[j] !== ch) {
                    if (src[j] === "`") j++;
                    j++;
                }
                if (j < n) j++;
                out += wrapTok("tok-str", src.slice(i, j));
                i = j;
                continue;
            }

            // Variables ($LASTEXITCODE, $Name)
            if (ch === "$" && isIdentStart(src[i + 1] || "")) {
                let j = i + 2;
                while (j < n && isIdentChar(src[j])) j++;
                out += wrapTok("tok-var", src.slice(i, j));
                i = j;
                continue;
            }

            // CLI flags (-GameDir, --headless, --preset)
            if (ch === "-" && (i === 0 || /\s/.test(src[i - 1])) &&
                (isIdentStart(src[i + 1] || "") || src[i + 1] === "-")) {
                let j = i + 1;
                while (j < n && (isIdentChar(src[j]) || src[j] === "-")) j++;
                out += wrapTok("tok-flag", src.slice(i, j));
                i = j;
                continue;
            }

            // Numbers
            if (isDigit(ch) && (i === 0 || !isIdentChar(src[i - 1]))) {
                let j = i;
                while (j < n && (isDigit(src[j]) || src[j] === ".")) j++;
                out += wrapTok("tok-lit", src.slice(i, j));
                i = j;
                continue;
            }

            // Keywords / commands
            if (isIdentStart(ch)) {
                let j = i + 1;
                while (j < n && isIdentChar(src[j])) j++;
                const word = src.slice(i, j);
                if (PS_KEYWORDS.has(word.toLowerCase())) {
                    out += wrapTok("tok-kw", word);
                } else {
                    out += escHtml(word);
                }
                i = j;
                continue;
            }

            out += escHtml(ch);
            i++;
        }

        return out;
    }

    function highlightAllCode() {
        document.querySelectorAll(".code-block pre code").forEach(function (el) {
            if (el.classList.contains("language-lua")) {
                el.innerHTML = highlightLua(el.textContent);
            } else if (el.classList.contains("language-powershell")) {
                el.innerHTML = highlightPowerShell(el.textContent);
            }
        });
    }

    // 1. Theme Persistence
    const savedTheme = localStorage.getItem("ski_docs_theme") || "dark";
    document.documentElement.setAttribute("data-theme", savedTheme);

    // 2. Build Topbar, Sidebar, TOC & Search Modal
    function buildShell() {
        const topbar = document.getElementById("topbar");
        if (topbar) {
            topbar.innerHTML =
                '<div class="topbar-left">' +
                '<button class="icon-btn menu-toggle" id="menuToggle" aria-label="Toggle Menu">&#9776;</button>' +
                '<a class="brand" href="' + joinRoot("index.html") + '">' +
                '<span>Ski Engine Docs</span>' +
                '<span class="brand-badge">v0.1.0</span>' +
                '</a>' +
                '</div>' +
                '<div class="topbar-right">' +
                '<button class="icon-btn" id="searchOpenBtn">Search <kbd>Ctrl K</kbd></button>' +
                '<button class="icon-btn" id="themeToggleBtn" title="Toggle Dark/Light Theme">Theme</button>' +
                '</div>';
        }

        const sidebar = document.getElementById("sidebar");
        if (sidebar) {
            let html = "";
            for (const sec of NAV_SECTIONS) {
                html += '<div class="nav-group"><div class="nav-group-title">' + sec.title + '</div><ul class="nav-list">';
                for (const item of sec.items) {
                    const active = item.id === currentPage ? ' class="active"' : "";
                    html += '<li><a href="' + joinRoot(item.href) + '"' + active + '>' + item.label + '</a></li>';
                }
                html += '</ul></div>';
            }
            sidebar.innerHTML = html;
        }

        // Build right-hand "On This Page" TOC from h2/h3 inside .content
        const toc = document.getElementById("toc");
        const content = document.querySelector(".content");
        if (toc && content) {
            const headings = content.querySelectorAll("h2[id], h3[id]");
            if (headings.length > 0) {
                let html = '<div class="toc-title">On This Page</div><ul>';
                headings.forEach(function (h) {
                    const cls = h.tagName === "H3" ? ' class="toc-h3"' : "";
                    html += '<li' + cls + '><a href="#' + h.id + '">' + h.textContent + '</a></li>';
                });
                html += '</ul>';
                toc.innerHTML = html;
            } else {
                toc.style.display = "none";
            }
        }

        // Apply syntax highlighting to Lua & PowerShell blocks
        highlightAllCode();

        // Inject copy buttons into every .code-block
        document.querySelectorAll(".code-block").forEach(function (block) {
            const btn = document.createElement("button");
            btn.className = "copy-btn";
            btn.type = "button";
            btn.textContent = "Copy";
            btn.addEventListener("click", function () {
                const code = block.querySelector("code");
                if (!code) return;
                const text = code.textContent;
                if (navigator.clipboard && navigator.clipboard.writeText) {
                    navigator.clipboard.writeText(text).then(function () {
                        btn.textContent = "Copied!";
                        setTimeout(function () { btn.textContent = "Copy"; }, 1400);
                    });
                } else {
                    const ta = document.createElement("textarea");
                    ta.value = text;
                    document.body.appendChild(ta);
                    ta.select();
                    document.execCommand("copy");
                    document.body.removeChild(ta);
                    btn.textContent = "Copied!";
                    setTimeout(function () { btn.textContent = "Copy"; }, 1400);
                }
            });
            block.appendChild(btn);
        });

        // Mobile sidebar toggle
        const menuBtn = document.getElementById("menuToggle");
        if (menuBtn && sidebar) {
            menuBtn.addEventListener("click", function () {
                sidebar.classList.toggle("open");
            });
        }

        // Theme toggle
        const themeBtn = document.getElementById("themeToggleBtn");
        if (themeBtn) {
            const updateThemeLabel = function () {
                const cur = document.documentElement.getAttribute("data-theme");
                themeBtn.textContent = cur === "dark" ? "Light Mode" : "Dark Mode";
            };
            updateThemeLabel();
            themeBtn.addEventListener("click", function () {
                const next = document.documentElement.getAttribute("data-theme") === "dark" ? "light" : "dark";
                document.documentElement.setAttribute("data-theme", next);
                localStorage.setItem("ski_docs_theme", next);
                updateThemeLabel();
            });
        }

        buildSearchModal();
    }

    // 3. Offline Search Modal (powered by assets/search_index.js)
    function buildSearchModal() {
        const backdrop = document.createElement("div");
        backdrop.className = "search-backdrop";
        backdrop.id = "searchBackdrop";
        backdrop.innerHTML =
            '<div class="search-modal" role="dialog" aria-label="Search documentation">' +
            '<div class="search-input-wrap">' +
            '<input class="search-input" id="searchInput" type="text" placeholder="Search Lua API, guides, or tutorials (e.g. physics.attach, ccd, overlay)..." autocomplete="off" />' +
            '<kbd>Esc</kbd>' +
            '</div>' +
            '<ul class="search-results" id="searchResults"></ul>' +
            '</div>';
        document.body.appendChild(backdrop);

        const input = document.getElementById("searchInput");
        const results = document.getElementById("searchResults");

        function openSearch() {
            backdrop.classList.add("open");
            input.value = "";
            renderResults("");
            setTimeout(function () { input.focus(); }, 10);
        }

        function closeSearch() {
            backdrop.classList.remove("open");
        }

        function renderResults(query) {
            const index = window.SKI_SEARCH_INDEX || [];
            if (index.length === 0) {
                results.innerHTML = '<li class="search-empty">Search index not loaded yet. Add assets/search_index.js.</li>';
                return;
            }
            const q = query.trim().toLowerCase();
            const matches = q === ""
                ? index.slice(0, 10)
                : index.filter(function (entry) {
                    return (
                        entry.title.toLowerCase().includes(q) ||
                        entry.section.toLowerCase().includes(q) ||
                        (entry.keywords && entry.keywords.toLowerCase().includes(q))
                    );
                }).slice(0, 20);

            if (matches.length === 0) {
                results.innerHTML = '<li class="search-empty">No matches for "' + escHtml(query) + '"</li>';
                return;
            }

            results.innerHTML = matches.map(function (m) {
                return '<li><a href="' + joinRoot(m.href) + '">' +
                    '<div class="search-res-title">' + m.title + '</div>' +
                    '<div class="search-res-meta">' + m.section + ' &mdash; ' + m.summary + '</div>' +
                    '</a></li>';
            }).join("");
        }

        const openBtn = document.getElementById("searchOpenBtn");
        if (openBtn) openBtn.addEventListener("click", openSearch);
        backdrop.addEventListener("click", function (e) {
            if (e.target === backdrop) closeSearch();
        });
        input.addEventListener("input", function () { renderResults(input.value); });

        document.addEventListener("keydown", function (e) {
            if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
                e.preventDefault();
                openSearch();
            } else if (e.key === "Escape" && backdrop.classList.contains("open")) {
                closeSearch();
            }
        });
    }

    buildShell();
})();
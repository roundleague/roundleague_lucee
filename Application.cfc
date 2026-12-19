component {
    this.name = "RoundLeague";
    this.datasource = "roundleague";
    this.sessionManagement = true;
    this.restEnabled = true;
    this.restSettings = {
        cfclocation = "/",
        skipCFCWithError = true
    };

    function onApplicationStart() {
        session.LoggedIn = false;

        // ✅ Load API keys into application scope
        // Note: CFML secrets live in api-keys.cfm (Stripe, Jira, admin API key); .env is only for docker-compose / MySQL creds. Consolidate to .env once we have a working CFML env-loader.
        include "api-keys.cfm";

        setApiBase();
        setDeployVersion();

        return true;
    }

    function onRequestStart() {
        // Self-heal if application scope was cleared (e.g. server restart without onApplicationStart firing)
        if (NOT isDefined("application.apiBase")) {
            include "api-keys.cfm";
            setApiBase();
        }
        if (NOT isDefined("application.deployVersion")) {
            setDeployVersion();
        }

        // Admin dashboard: only the player accounts listed in adminPlayerIDs(), signed in
        // through the player login (pages/Login/captains_login.cfm). The StatsApp also accepts
        // the shared stat-keeper login (pages/Login/login.cfm -> checkCredentials.cfm).
        // Both areas embed application.adminApiKey in their JavaScript.
        if (findNoCase("/admin-dashboard/", CGI.SCRIPT_NAME) EQ 1 AND NOT isAdminSession()) {
            denyAccess("/pages/Login/captains_login.cfm");
        }
        if (findNoCase("/pages/StatsApp/", CGI.SCRIPT_NAME) EQ 1 AND NOT (isStaffSession() OR isAdminSession())) {
            denyAccess("/pages/Login/login.cfm");
        }
    }

    private void function denyAccess(required string loginUrl) {
        if (CGI.REQUEST_METHOD EQ "GET") {
            location(url = arguments.loginUrl, addToken = false);
        }
        cfheader(statusCode = 403, statusText = "Forbidden");
        writeOutput("Forbidden");
        abort;
    }

    // Player IDs allowed into the admin dashboard. ADMIN_PLAYER_IDS (comma-separated) overrides.
    private string function adminPlayerIDs() {
        var env = server.system.environment;
        if (structKeyExists(env, "ADMIN_PLAYER_IDS") AND len(trim(env.ADMIN_PLAYER_IDS))) {
            return replace(env.ADMIN_PLAYER_IDS, " ", "", "all");
        }
        return "1001,536"; // Tim, Rich
    }

    private boolean function isAdminSession() {
        return structKeyExists(session, "playerLoggedIn") AND isBoolean(session.playerLoggedIn) AND session.playerLoggedIn
            AND structKeyExists(session, "playerID") AND val(session.playerID) GT 0
            AND listFind(adminPlayerIDs(), val(session.playerID)) GT 0;
    }

    private boolean function isStaffSession() {
        return structKeyExists(session, "loggedIn") AND isBoolean(session.loggedIn) AND session.loggedIn
            AND structKeyExists(session, "currentSessionUserID") AND val(session.currentSessionUserID) GT 0;
    }

    private function setApiBase() {
        // Production sets API_BASE in docker-compose. Without it, the first request after a
        // restart decided the URL — and the container's own health check hits 127.0.0.1,
        // which pinned production to http://localhost:3001.
        if (structKeyExists(server.system.environment, "API_BASE") AND len(trim(server.system.environment.API_BASE))) {
            application.apiBase = trim(server.system.environment.API_BASE);
            return;
        }
        if (CGI.SERVER_NAME contains "localhost" OR CGI.SERVER_NAME contains "127.0.0.1") {
            application.apiBase = "http://localhost:3001";
        } else {
            application.apiBase = "https://round-league-api.onrender.com";
        }
    }

    private function setDeployVersion() {
        var versionFile = expandPath("/version.txt");
        if (fileExists(versionFile)) {
            try {
                application.deployVersion = trim(fileRead(versionFile));
            } catch (any e) {
                application.deployVersion = "unknown";
            }
        } else {
            application.deployVersion = "dev-local";
        }
    }

    // Requests for .cfm pages that don't exist. Without this, Lucee throws a missinginclude
    // into onError(), which emails admins — a crawler hitting dead URLs floods the inbox.
    function onMissingTemplate(targetPage) {
        var qs = len(CGI.QUERY_STRING) ? "?" & CGI.QUERY_STRING : "";

        // Mis-resolved player profile links (e.g. /Player_Profiles/player-profile-2.cfm at the
        // site root): permanently redirect to the real page so crawlers update their index.
        var m = reFindNoCase("/Player_Profiles/([A-Za-z0-9_\-]+\.cfm)$", arguments.targetPage, 1, true);
        if (m.pos[1] GT 0) {
            var fileName = mid(arguments.targetPage, m.pos[2], m.len[2]);
            if (fileExists(expandPath("/pages/Teams/Player_Profiles/" & fileName))) {
                location(url = "/pages/Teams/Player_Profiles/" & fileName & qs, addToken = false, statusCode = 301);
                return true;
            }
        }

        cfheader(statusCode = 404, statusText = "Not Found");
        writeOutput("<!DOCTYPE html><html><head><title>Page not found</title></head><body>" &
            "<div style=""font-family:sans-serif;text-align:center;padding:80px 20px;"">" &
            "<img src=""/assets/img/Logos/4_trimmed.png"" alt=""The Round League"" style=""max-width:220px;width:100%;height:auto;margin-bottom:28px;"">" &
            "<h1>Page not found</h1><p>That page doesn't exist.</p>" &
            "<p><a href=""/"">Return to homepage</a></p></div></body></html>");
        return true;
    }

    function onError(exception, eventName) {
        var isLocal = (CGI.SERVER_NAME contains "localhost" OR CGI.SERVER_NAME contains "127.0.0.1");
        var errType = structKeyExists(exception, "type") ? left(exception.type, 200) : "Unknown";
        var errMsg  = structKeyExists(exception, "message") ? exception.message : "";
        var errDetail = (structKeyExists(exception, "detail") AND isSimpleValue(exception.detail)) ? exception.detail : "";
        // Rejected user input (cfthrow type="Validation"), not a bug: log it, but don't email admins.
        var isValidation = (errType EQ "Validation");
        var errFile = "";
        var pageURL = CGI.SCRIPT_NAME & (len(CGI.QUERY_STRING) ? "?" & CGI.QUERY_STRING : "");
        var errLine = 0;
        if (structKeyExists(exception, "tagContext") AND isArray(exception.tagContext) AND arrayLen(exception.tagContext)) {
            var topContext = exception.tagContext[1];
            if (structKeyExists(topContext, "line")) errLine = topContext.line;
            if (structKeyExists(topContext, "template")) errFile = topContext.template;
        }

        // Try to reuse the real site header (nav bar) for a consistent look. Falls back
        // to a bare page below if header.cfm itself throws (e.g. the DB is down, which
        // could be the very reason onError() fired in the first place).
        var headerHTML = "";
        var headerRendered = false;
        try {
            savecontent variable="headerHTML" {
                include "/header.cfm";
            }
            headerRendered = true;
        } catch (any e) {
            headerRendered = false;
        }

        var fingerprint = createObject("component", "library.bugLogger").logBug(exception, pageURL);

        try {
            if (NOT isLocal AND NOT isValidation) {
                var mailGate = createObject("component", "api.RateLimiter").check("bugmail_" & fingerprint, 1, 3600);
                if (mailGate.allowed) {
                    cfmail(
                        from = "mailadmin@theroundleague.com",
                        to = "huynt553@gmail.com,rosasmoses9@gmail.com,evelyn.cooper.lhs@gmail.com",
                        subject = "RoundLeague Error: " & errType,
                        type = "text"
                    ) {
                        writeOutput("An error occurred on The Round League site." & chr(10) & chr(10) &
                            "Type: " & errType & chr(10) &
                            "Page: " & pageURL & chr(10) &
                            "Where: " & errFile & " (line " & errLine & ")" & chr(10) &
                            "Time: " & dateFormat(now(), "mmm d, yyyy") & " " & timeFormat(now(), "h:mm tt") & chr(10) & chr(10) &
                            "Message:" & chr(10) & left(errMsg, 500) & chr(10) & chr(10) &
                            "Detail:" & chr(10) & left(errDetail, 1000));
                    }
                }
            }
        } catch (any e) {}

        if (isLocal) {
            writeOutput("<!DOCTYPE html><html><head><title>Lucee Error (local)</title></head><body style=""font-family:sans-serif;padding:20px;"">");
            writeOutput("<h1 style=""color:##b00020;"">" & errType & "</h1>");
            writeOutput("<p><strong>Message:</strong> " & encodeForHTML(errMsg) & "</p>");
            if (structKeyExists(exception, "detail") AND len(exception.detail)) {
                writeOutput("<p><strong>Detail:</strong> " & encodeForHTML(exception.detail) & "</p>");
            }
            writeOutput("<p><strong>Page:</strong> " & encodeForHTML(pageURL) & " (line " & errLine & ")</p>");
            writeDump(var: exception, label: "Full Exception");
            writeOutput("</body></html>");
            return;
        }

        var errorCard = "<div style=""font-family:sans-serif;text-align:center;padding:80px 20px;"">" &
            "<img src=""/assets/img/Logos/4_trimmed.png"" alt=""The Round League"" style=""max-width:220px;width:100%;height:auto;margin-bottom:28px;"">" &
            "<h1>Something went wrong</h1><p>Our team has been notified and is looking into it.</p>" &
            "<p><a href=""/"">Return to homepage</a></p></div>";
        if (isValidation) {
            // Validation messages are fixed strings written in our own code, so they're safe to show the user.
            errorCard = "<div style=""font-family:sans-serif;text-align:center;padding:80px 20px;"">" &
                "<img src=""/assets/img/Logos/4_trimmed.png"" alt=""The Round League"" style=""max-width:220px;width:100%;height:auto;margin-bottom:28px;"">" &
                "<h1>Please check your registration</h1><p>" & encodeForHTML(errMsg) & "</p>" &
                "<p><a href=""javascript:history.back()"">Go back and fix it</a></p></div>";
        }

        if (headerRendered) {
            writeOutput(headerHTML);
            writeOutput(errorCard);
            writeOutput("</body></html>");
        } else {
            writeOutput("<!DOCTYPE html><html><head><title>Something went wrong</title></head><body>" &
                errorCard &
                "</body></html>");
        }
    }
}

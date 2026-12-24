component {

    // Player photos live in /assets/img/PlayerProfiles. Two Linux gotchas after the move
    // off Hostek (Windows): fileExists("/assets/...") is not the web root, and the web
    // server matches file names case-sensitively while Lucee's fileExists() does not.
    // So look up the real file name from a directory listing and link to that exact name.
    public string function playerPhotoURL(
        required any playerID,
        string teamName = "",
        string firstName = "",
        string lastName = ""
    ) {
        var base = "/assets/img/PlayerProfiles/";
        var exts = ["jpg", "jpeg", "png"];
        var files = folderIndex(base);
        var id = val(arguments.playerID);

        if (id GT 0) {
            for (var ext in exts) {
                var key = id & "." & ext;
                if (structKeyExists(files, key)) {
                    return base & files[key];
                }
            }
        }

        // Older photos were filed by team: "<team>/<First> <Last> - 1.JPG"
        if (len(trim(arguments.teamName)) AND structKeyExists(files, lcase(arguments.teamName))) {
            var teamDir = base & files[lcase(arguments.teamName)] & "/";
            var teamFiles = folderIndex(teamDir);
            for (var ext in exts) {
                var key = lcase(arguments.firstName & " " & arguments.lastName & " - 1." & ext);
                if (structKeyExists(teamFiles, key)) {
                    return teamDir & teamFiles[key];
                }
            }
        }

        return base & "default.JPG";
    }

    // lower-cased name -> real name for one folder, cached for 5 minutes so new uploads show up
    private struct function folderIndex(required string webPath) {
        var cacheKey = "photoFolderIndex_" & hash(arguments.webPath);
        if (NOT structKeyExists(application, cacheKey)
            OR dateDiff("n", application[cacheKey].builtAt, now()) GTE 5) {
            var index = {};
            var dir = expandPath(arguments.webPath);
            if (directoryExists(dir)) {
                for (var name in directoryList(dir, false, "name")) {
                    index[lcase(name)] = name;
                }
            }
            application[cacheKey] = { builtAt: now(), files: index };
        }
        return application[cacheKey].files;
    }
}

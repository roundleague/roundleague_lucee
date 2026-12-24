component {

    // Player photos live in /assets/img/PlayerProfiles. Hostek ran on Windows, where
    // fileExists("/assets/...") found the web root and file names ignored case; on Linux
    // neither holds, so resolve through expandPath() and try the common extensions.
    public string function playerPhotoURL(
        required any playerID,
        string teamName = "",
        string firstName = "",
        string lastName = ""
    ) {
        var base = "/assets/img/PlayerProfiles/";
        var exts = ["JPG", "jpg", "jpeg", "JPEG", "png", "PNG"];
        var id = val(arguments.playerID);

        if (id GT 0) {
            for (var ext in exts) {
                if (fileExists(expandPath(base & id & "." & ext))) {
                    return base & id & "." & ext;
                }
            }
        }

        // Older photos were filed by team: "<team>/<First> <Last> - 1.JPG"
        if (len(trim(arguments.teamName))) {
            var stem = arguments.teamName & "/" & arguments.firstName & " " & arguments.lastName & " - 1.";
            for (var ext in exts) {
                if (fileExists(expandPath(base & stem & ext))) {
                    return base & stem & ext;
                }
            }
        }

        return base & "default.JPG";
    }
}

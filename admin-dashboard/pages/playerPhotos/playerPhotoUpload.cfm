<cfoutput>
<cfset playerIDList = form.playerIDList>

<cfloop list="#playerIDList#" index="count" item="i">
	<cfif len(trim(form["photo_player_" & i])) NEQ 0>
		<!--- If a picture was uploaded for this player: remove any old copy under another
		      extension or letter case (Linux is case-sensitive), then save as <id>.JPG --->
		<cfset photoDir = expandPath("/assets/img/PlayerProfiles")>
		<cfloop array="#directoryList(photoDir, false, 'name')#" index="photoName">
			<cfif listFindNoCase("#i#.jpg,#i#.jpeg,#i#.png", photoName) AND photoName NEQ "#i#.JPG">
				<cffile action="delete" file="#photoDir#/#photoName#">
			</cfif>
		</cfloop>
	    <cffile 
		    action="upload" 
		    fileField="photo_player_#i#" 
		    destination="#expandPath('/assets/img/PlayerProfiles/' & i & '.JPG')#"
		    nameConflict="overwrite">
	</cfif>
</cfloop>

<!-- The actual snackbar -->
<div id="snackbar">Photos have been updated.</div>

</cfoutput>
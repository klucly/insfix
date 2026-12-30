"Resource/UI/GameUI/GameSettings.res"
{
	"GameSettings"
	{	
		"ControlName"			"Frame"
		"fieldName"				"GameSettings"
		"xpos"					"485"
		"ypos"					"110"
		"wide"					"f555"
		"tall"					"336"
		"autoResize"			"0"
		"pinCorner"				"0"
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"0"
		"PaintBackgroundType"	"0"
		proportionalToParent	1

		LblTitle
		{
			ControlName				Label
			proportionalToParent	1
			xpos					0
			ypos					0
			wide					f
			tall					30
			
			labelText				"#GameUI_Game"
			textAlignment			west
			font					FoundationSans20
			textInsetX				20
			use_proportional_insets 1
			allcaps					1
		}
	}

	"btnConsole"
	{
		"ControlName"			"HybridButton"
		"fieldName"				"btnConsole"
		"xpos"					"0"
		"ypos"					"32"
		"wide"					"462"	[$WIN32WIDE]

		//Non-Widescreen
		"wide"					"400"	[!$WIN32WIDE]

		"tall"					"24"
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"1"
		"wrap"					"1"
		"navUp"					"btnInsFixTrack"
		"navDown"				"btnGameInstructor"
		"labelText"				"#GameUI_Console"
		"style"					"DialogListButton"
		"list"
		{
			"#GameUI_Disable"		"ConsoleDisabled"
			"#GameUI_Enable"		"ConsoleEnabled"
		}
	}

	"btnGameInstructor"
	{
		"ControlName"			"HybridButton"
		"fieldName"				"btnGameInstructor"
		"xpos"					"0"
		"ypos"					"56"
		"wide"					"462"	[$WIN32WIDE]

		//Non-Widescreen
		"wide"					"400"	[!$WIN32WIDE]

		"tall"					"24"
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"0"
		"wrap"					"1"
		"navUp"					"btnConsole"
		"navDown"				"btnHQAnnouncer"
		"labelText"				"#GameUI_GameInstructor"
		"style"					"DialogListButton"
		"list"
		{
			"#GameUI_Disable"		"GameInstructorDisabled"
			"#GameUI_Enable"		"GameInstructorEnabled"
		}
	}	

	"btnHQAnnouncer"
	{
		"ControlName"			"HybridButton"
		"fieldName"				"btnHQAnnouncer"
		"xpos"					"0"
		"ypos"					"80"
		"wide"					"462"	[$WIN32WIDE]

		//Non-Widescreen
		"wide"					"400"	[!$WIN32WIDE]

		"tall"					"24"
		"visible"				"1"
		"enabled"				"1"
		"tabPosition"			"0"
		"wrap"					"1"
		"navUp"					"btnGameInstructor"
		"navDown"				"btnAutoBipod"
		"labelText"				"#GameUI_HQAnnouncer"
		"style"					"DialogListButton"
		"list"
		{
			"#GameUI_Disable"		"HqMessagesDisabled"
			"#GameUI_Enable"		"HqMessagesEnabled"
		}
	}	
	
	"btnAutoBipod"
	{
		"ControlName"			"HybridButton"
		"fieldName"				"btnAutoBipod"
		"xpos"					"0"
		"ypos"					"104"
		"wide"					"462"	[$WIN32WIDE]

		//Non-Widescreen
		"wide"					"400"	[!$WIN32WIDE]

		"tall"					"24"
		"visible"				"1"
		"enabled"				"1"
		"wrap"					"1"
		"tabPosition"			"0"
		"navUp"					"btnHQAnnouncer"
		"navDown"				"btnGrenadeAutoSwitch"
		"labelText"				"#GameUI_AutoBipod"
		"style"					"DialogListButton"
		"list"
		{
			"#GameUI_Disable"				"AutoBipodDisabled"
			"#GameUI_OptionProneOnly"		"AutoBipodProneOnly"
			"#GameUI_OptionProneAndCrouch"	"AutoBipodProneAndCrouch"
			"#GameUI_OptionAnyStance"		"AutoBipodAnyStance"
		}
	}

	"btnGrenadeAutoSwitch"
	{
		"ControlName"			"HybridButton"
		"fieldName"				"btnGrenadeAutoSwitch"
		"xpos"					"0"
		"ypos"					"128"
		"wide"					"462"	[$WIN32WIDE]

		//Non-Widescreen
		"wide"					"400"	[!$WIN32WIDE]

		"tall"					"24"
		"visible"				"1"
		"enabled"				"1"
		"wrap"					"1"
		"tabPosition"			"0"
		"navUp"					"btnAutoBipod"
		"navDown"				"btnVipPreference"
		"labelText"				"#GameUI_GrenadeAutoSwitch"
		"style"					"DialogListButton"
		"list"
		{
			"#GameUI_Disable"		"GrenadeAutoSwitchDisabled"
			"#GameUI_Enable"		"GrenadeAutoSwitchEnabled"
		}
	}

	"btnVipPreference"
	{
		"ControlName"			"HybridButton"
		"fieldName"				"btnVipPreference"
		"xpos"					"0"
		"ypos"					"152"
		"wide"					"462"	[$WIN32WIDE]

		//Non-Widescreen
		"wide"					"400"	[!$WIN32WIDE]

		"tall"					"24"
		"visible"				"1"
		"enabled"				"1"
		"wrap"					"1"
		"tabPosition"			"0"
		"navUp"					"btnGrenadeAutoSwitch"
		"navDown"				"btnUseOpensKit"
		"labelText"				"#GameUI_VipPreference"
		"style"					"DialogListButton"
		"list"
		{
			"#GameUI_Never"			"VipPreferenceNever"
			"#GameUI_Indifferent"	"VipPreferenceIndifferent"
			"#GameUI_Priority"		"VipPreferencePriority"
		}
	}
	
	"btnUseOpensKit"
	{
		"ControlName"			"HybridButton"
		"fieldName"				"btnUseOpensKit"
		"xpos"					"0"
		"ypos"					"176"
		"wide"					"462"	[$WIN32WIDE]

		//Non-Widescreen
		"wide"					"400"	[!$WIN32WIDE]

		"tall"					"24"
		"visible"				"1"
		"enabled"				"1"
		"wrap"					"1"
		"tabPosition"			"0"
		"navUp"					"btnVipPreference"
		"navDown"				"btnRadialControl"
		"labelText"				"#GameUI_UseOpensKit"
		"style"					"DialogListButton"
		"list"
		{
			"#GameUI_Disable"		"UseOpensKitDisabled"
			"#GameUI_Enable"		"UseOpensKitEnabled"
		}
	}
	
	"btnRadialControl"
	{
		"ControlName"			"HybridButton"
		"fieldName"				"btnRadialControl"
		"xpos"					"0"
		"ypos"					"200"
		"wide"					"462"	[$WIN32WIDE]

		//Non-Widescreen
		"wide"					"400"	[!$WIN32WIDE]

		"tall"					"24"
		"visible"				"1"
		"enabled"				"1"
		"wrap"					"1"
		"tabPosition"			"0"
		"navUp"					"btnUseOpensKit"
		"navDown"				"btnHideSpam"
		"labelText"				"#GameUI_RadialControlStyle"
		"style"					"DialogListButton"
		"list"
		{
			"#GameUI_Default"		"RadialDefault"
			"#GameUI_Scrolling"		"RadialScrolling"
			"#GameUI_Numbered"		"RadialNumbered"
        }       
    }

	"LblInsFix"
	{
		ControlName				Label
		proportionalToParent	1
		xpos					0
		ypos					226
		wide					f
		tall					26

		labelText				"InsFix"
		textAlignment			west
		font					FoundationSans20
		textInsetX				20
		use_proportional_insets 1
		allcaps					1
	}

	"LblSpamHint"
	{
		ControlName				Label
		fieldName				"LblSpamHint"
		xpos					0
		ypos					252
		"wide"					"462"	[$WIN32WIDE]
		"wide"					"400"	[!$WIN32WIDE]
		tall					24

		labelText				"May need a restart"
		textAlignment			west
		font					FoundationSans14
		textInsetX				20
		use_proportional_insets 1
		allcaps					0
		wrap					0
	}

	"btnHideSpam"
	{
		"ControlName"			"HybridButton"
		"fieldName"				"btnHideSpam"
		"xpos"					"0"
		"ypos"					"280"
		"wide"					"462"	[$WIN32WIDE]

		//Non-Widescreen
		"wide"					"400"	[!$WIN32WIDE]

		"tall"					"24"
		"visible"				"1"
		"enabled"				"1"
		"wrap"					"1"
		"tabPosition"			"0"
		"navUp"					"btnRadialControl"
		"navDown"				"btnInsFixTrack"
		"labelText"				"Hide spam servers"
		"style"					"DialogListButton"
		"list"
		{
			"#GameUI_Disable"		"SpamOff"
			"#GameUI_Enable"		"SpamOn"
		}
	}

	"btnInsFixTrack"
	{
		"ControlName"			"HybridButton"
		"fieldName"				"btnInsFixTrack"
		"xpos"					"0"
		"ypos"					"308"
		"wide"					"462"	[$WIN32WIDE]

		//Non-Widescreen
		"wide"					"400"	[!$WIN32WIDE]

		"tall"					"24"
		"visible"				"1"
		"enabled"				"1"
		"wrap"					"1"
		"tabPosition"			"0"
		"navUp"					"btnHideSpam"
		"navDown"				"btnConsole"
		"labelText"				"Update track"
		"style"					"DialogListButton"
		"list"
		{
			"Release"		"InsFixRelease"
			"Prerelease"		"InsFixPrerelease"
		}
	}
} 

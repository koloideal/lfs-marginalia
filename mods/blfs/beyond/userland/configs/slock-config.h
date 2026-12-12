/* user and group to drop privileges to */
static const char *user  = "nobody";
static const char *group = "nogroup";

static const char *colorname[NUMCOLS] = {
	[INIT] =   "#282828",   /* after initialization — gruvbox bg */
	[INPUT] =  "#d79921",   /* during input — gruvbox yellow */
	[FAILED] = "#cc241d",   /* wrong password — gruvbox red */
};

/* treat a cleared input like a wrong password (color) */
static const int failonclear = 1;

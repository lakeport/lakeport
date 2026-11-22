#!/usr/bin/env node
'use strict';

// Delegates to lakeport init with all flags preserved (--template, --targets, --tailwind, --yes, etc.)
process.argv.splice(2, 0, 'init');
require('lakeport/cli.cjs');

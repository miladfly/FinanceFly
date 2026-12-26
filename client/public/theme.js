// applied before the app loads, so the page does not flash in the wrong theme (kept as a file for the CSP)
(function () { try { var t = localStorage.getItem('ff-theme'); if (t) document.documentElement.dataset.theme = t; } catch (e) {} })();

// webR in Node: start, install a package set, run checks, report one line.
// Usage: node run.mjs <small|pipeline>     (needs `npm install webr`)
import { WebR } from 'webr';

const sets = {
  small: ['dplyr', 'readr', 'httr2', 'jsonlite'],
  pipeline: ['tidyverse', 'targets', 'tarchetypes', 'crew', 'httr2', 'jsonlite',
    'duckdb', 'arrow', 'data.table', 'qs2', 'sf', 'openxlsx2', 'rmarkdown', 'quarto', 'gt',
    'nanoparquet'],
};
const set = process.argv[2] ?? 'small';
const pkgs = sets[set];
const secs = (t) => ((performance.now() - t) / 1000).toFixed(1);

const checks = {
  dplyr: `nrow(dplyr::summarise(mtcars, m = mean(mpg), .by = cyl)) == 3`,
  readr: `{f <- tempfile(fileext = ".csv.gz"); readr::write_csv(mtcars, f); nrow(readr::read_csv(f, show_col_types = FALSE)) == 32}`,
  base_download: `{f <- tempfile(); download.file("https://p3m.dev/__api__/status", f, quiet = TRUE); file.size(f) > 1000}`,
  httr2_direct: `httr2::resp_status(httr2::req_perform(httr2::req_timeout(httr2::request("https://p3m.dev/__api__/status"), 10))) == 200`,
  ...(set === 'pipeline' && {
    data_table: `data.table::as.data.table(mtcars)[, sum(mpg)] > 0`,
    duckdb: `{con <- DBI::dbConnect(duckdb::duckdb()); DBI::dbGetQuery(con, "select 42 as x")$x == 42}`,
    arrow: `requireNamespace("arrow", quietly = TRUE)`,
    nanoparquet: `{f <- tempfile(); nanoparquet::write_parquet(mtcars, f); nrow(nanoparquet::read_parquet(f)) == 32}`,
    qs2: `requireNamespace("qs2", quietly = TRUE)`,
    sf_proj: `{p <- sf::st_transform(sf::st_sfc(sf::st_point(c(-77, 38.9)), crs = 4326), 5070); abs(sf::st_coordinates(p)[1] - 1620000) < 5e4}`,
    ggplot_png: `{f <- tempfile(fileext = ".png"); ggplot2::ggsave(f, ggplot2::ggplot(mtcars, ggplot2::aes(wt, mpg)) + ggplot2::geom_point(), width = 4, height = 3, dpi = 72); file.size(f) > 3000}`,
    openxlsx2: `{f <- tempfile(fileext = ".xlsx"); openxlsx2::write_xlsx(mtcars, f); nrow(openxlsx2::read_xlsx(f)) == 32}`,
    gt: `nchar(gt::as_raw_html(gt::gt(head(mtcars)))) > 1000`,
    targets_default: `{d <- tempfile(); dir.create(d); setwd(d); writeLines(c("library(targets)", "list(tar_target(x, 1:4), tar_target(y, x^2, pattern = map(x)), tar_target(z, sum(y)))"), "_targets.R"); targets::tar_make(reporter = "silent"); targets::tar_read(z) == 30}`,
    targets_in_process: `{d <- tempfile(); dir.create(d); setwd(d); writeLines(c("library(targets)", "list(tar_target(x, 1:4), tar_target(y, x^2, pattern = map(x)), tar_target(z, sum(y)))"), "_targets.R"); targets::tar_make(callr_function = NULL, reporter = "silent"); targets::tar_read(z) == 30}`,
    crew: `{ctl <- crew::crew_controller_local(workers = 1); ctl$start(); on.exit(ctl$terminate()); ctl$push("a", 1 + 1); ctl$wait(seconds_timeout = 10); ctl$pop()$result[[1]] == 2}`,
  }),
};

let t = performance.now();
const webR = new WebR({ interactive: false });
await webR.init();
const init_s = secs(t);
t = performance.now();
await webR.installPackages(pkgs, { quiet: true });
const install_s = secs(t);
const missing = await webR.evalRRaw(
  `setdiff(c(${pkgs.map((p) => `"${p}"`)}), rownames(installed.packages()))`, 'string[]');

const failed = [];
const only = process.env.ONLY?.split(',');
for (const [name, code] of Object.entries(checks)) {
  if (only && !only.includes(name)) continue;
  const t1 = performance.now();
  const run = webR.evalRString(
    `tryCatch(if (isTRUE(suppressMessages(suppressWarnings(local(${code}))))) "ok" else "not TRUE", error = function(e) paste("error:", conditionMessage(e)))`);
  const timer = new Promise((r) => setTimeout(() => r('timeout'), 45000));
  const res = await Promise.race([run, timer]).catch((e) => `crash: ${e.message}`);
  if (process.env.VERBOSE) console.error(`${name} ${secs(t1)}s ${res.slice(0, 260)}`);
  if (res !== 'ok') failed.push(name);
  if (res === 'timeout') break;
}
const rss = Math.round(process.memoryUsage().rss / 1e6);
console.log(`ROW,webr_node,${set},${process.arch},0,${init_s},${install_s},rss_mb=${rss},` +
  `${failed.length ? 'FAIL:' + failed.join('+') : 'ok'};missing=${missing.join('+') || 'none'};R=${webR.versionR}`);
process.exit(0);

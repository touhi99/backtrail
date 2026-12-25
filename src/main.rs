mod changes;
mod check;
mod cli;
mod clock;
mod config;
mod corrections;
mod coverage;
mod db;
mod docstale;
mod embed;
mod finish;
mod hooks;
mod howto;
mod ingest;
mod items;
mod kg;
mod mcp;
mod migrate;
mod proof;
mod prs;
mod recap;
mod resolve;
mod search;
mod server;
mod views;

fn main() {
    cli::run();
}

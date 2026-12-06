use crate::db::norm;
use crate::kg::has_word;
use aho_corasick::AhoCorasick;
use rusqlite::{Connection, params};

struct Entities {
    names: Vec<(String, String)>,
    aliases: Vec<(String, String)>,
    finder: AhoCorasick,
}

impl Entities {
    fn load(c: &Connection) -> Self {
        let mut st = c
            .prepare("SELECT e.id, e.name, ( SELECT group_concat(alias, char(31)) FROM entity_aliases a WHERE a.entity_id=e.id ) FROM entities e")
            .expect("prepare query");
        let rows: Vec<(String, String, String)> = st
            .query_map([], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, Option<String>>(2)?.unwrap_or_default(),
                ))
            })
            .expect("run query")
            .map(|row| row.expect("decode query row"))
            .collect();
        let mut aliases: Vec<(String, String)> = rows
            .iter()
            .flat_map(|(eid, _, al)| {
                al.split('\u{1f}')
                    .filter(|a| !a.is_empty())
                    .map(move |a| (a.to_string(), eid.clone()))
            })
            .collect();
        aliases.sort_by(|a, b| b.0.len().cmp(&a.0.len()).then(a.0.cmp(&b.0)));
        let names = rows
            .into_iter()
            .map(|(eid, name, _)| (eid, norm(&name)))
            .collect();
        let finder = AhoCorasick::new(aliases.iter().map(|a| &a.0)).expect("alias matcher builds");
        Self {
            names,
            aliases,
            finder,
        }
    }

    fn link(&self, c: &Connection, id: &str, thread: &str, hay: &str) -> usize {
        let mut masked = norm(hay);
        let mut present = vec![false; self.aliases.len()];
        for m in self.finder.find_overlapping_iter(&masked) {
            present[m.pattern().as_usize()] = true;
        }
        let mut by_alias: std::collections::HashSet<&str> = std::collections::HashSet::default();
        let pairs = &self.aliases;
        let mut i = 0;
        while i < pairs.len() {
            let alias = pairs[i].0.as_str();
            let end = i + pairs[i..].iter().take_while(|p| p.0 == alias).count();
            let hit = present[i..end].contains(&true) && has_word(&masked, alias);
            while i < end {
                if hit {
                    by_alias.insert(pairs[i].1.as_str());
                }
                i += 1;
            }
            if hit {
                masked = mask_word(&masked, alias);
            }
        }
        let thread = norm(thread);
        let mut insert = c
            .prepare_cached("INSERT OR IGNORE INTO claim_about(claim_id,entity_id,role) VALUES(?1,?2,'subject')")
            .expect("prepare query");
        let mut n = 0;
        for (eid, name) in &self.names {
            if *name == thread || by_alias.contains(eid.as_str()) {
                insert.execute(params![id, eid]).expect("write to database");
                n += 1;
            }
        }
        n
    }
}

pub fn move_claim(c: &Connection, id: &str, from: &str) {
    let Ok((thread, hay)) = c.query_row(
        "SELECT ifnull(thread,''), title||' '||ifnull(body,'')||' '||ifnull(quote,'') FROM claims WHERE id=?1",
        params![id],
        |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)),
    ) else {
        return;
    };
    c.execute(
        "DELETE FROM claim_about WHERE claim_id=?1 AND entity_id IN (SELECT id FROM entities WHERE lower(name)=lower(?2))",
        params![id, from],
    )
    .expect("write to database");
    link_claim(c, id, &thread, &hay);
}

pub fn link_claim(c: &Connection, id: &str, thread: &str, hay: &str) -> usize {
    Entities::load(c).link(c, id, thread, hay)
}

fn mask_word(text: &str, word: &str) -> String {
    let mut out = String::new();
    let mut from = 0;
    while let Some(i) = text[from..].find(word) {
        let (start, end) = (from + i, from + i + word.len());
        let before = text[..start]
            .chars()
            .next_back()
            .is_none_or(|ch| !ch.is_alphanumeric());
        let after = text[end..]
            .chars()
            .next()
            .is_none_or(|ch| !ch.is_alphanumeric());
        out.push_str(&text[from..start]);
        if before && after {
            out.push_str(&" ".repeat(word.len()));
        } else {
            out.push_str(&text[start..end]);
        }
        from = end;
    }
    out.push_str(&text[from..]);
    out
}

pub fn relink_all(c: &Connection) -> usize {
    let rows: Vec<(String, String, String)> = c
        .prepare("SELECT id, ifnull(thread,''), title||' '||ifnull(body,'')||' '||ifnull(quote,'') FROM claims")
        .expect("prepare query")
        .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
        .expect("run query")
        .map(|row| row.expect("decode query row"))
        .collect();
    let ents = Entities::load(c);
    let tx = c.is_autocommit().then(|| {
        rusqlite::Transaction::new_unchecked(c, rusqlite::TransactionBehavior::Immediate)
            .expect("begin transaction")
    });
    let n = rows
        .iter()
        .map(|(id, th, hay)| ents.link(c, id, th, hay))
        .sum();
    if let Some(tx) = tx {
        tx.commit().expect("commit transaction");
    }
    n
}

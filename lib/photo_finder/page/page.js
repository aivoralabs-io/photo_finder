(() => {
  const told = JSON.parse(document.getElementById('told').textContent);
  const words = told.words;
  let banks = told.banks;
  let open = null;
  const checks = {};
  const later = new Set();
  const at = (id) => document.getElementById(id);
  const say = (name, values = {}) => (words[name] || name).replace(/%\{(\w+)\}/g, (_, key) => values[key] ?? '');

  const make = (tag, text, kind) => {
    const it = document.createElement(tag);
    if (text) it.textContent = text;
    if (kind) it.className = kind;
    return it;
  };
  const button = (text, act, kind) => {
    const it = make('button', text, kind);
    it.type = 'button';
    it.onclick = act;
    return it;
  };
  const link = (text, url, kind) => {
    const it = make('a', text, kind);
    it.href = url;
    it.target = '_blank';
    it.rel = 'noopener noreferrer';
    return it;
  };

  const send = async (path, bank, more = {}) => {
    try {
      const answer = await fetch(told.base + path, {
        method: 'POST',
        credentials: 'same-origin',
        headers: { 'Content-Type': 'application/json', 'X-Photo-Finder-Token': told.token },
        body: JSON.stringify({ bank: bank.key, ...more }),
      });
      const said = await answer.json();
      if (said.banks) banks = said.banks;
      if (said.check) checks[bank.key] = said.check;
      return said;
    } catch {
      return { ok: false, why: 'failed' };
    }
  };

  const asks = (bank) => bank.fields.some((field) => field.needed);
  const ready = (bank) => (asks(bank) ? bank.state === 'ready' : bank.fields.some((field) => field.there));

  const card = (bank) => {
    const box = make('div', '', 'card');
    const status = make('p');
    status.setAttribute('role', 'status');
    const tell = (text, kind) => { status.textContent = text; status.className = kind || ''; };
    const busy = (whether) => box.querySelectorAll('button, input').forEach((it) => { it.disabled = whether; });
    const done = async (path, more, text) => {
      busy(true);
      tell(say('working'));
      const said = await send(path, bank, more);
      busy(false);
      if (!said.ok) return tell(say('why_' + said.why), 'bad');
      if (said.check === 'refused') return tell(say('check_refused'), 'bad');
      open = null;
      return draw(text || (said.check ? bank.title + ': ' + say('check_' + said.check) : ''));
    };

    box.append(make('h2', bank.title), make('p', bank.purpose, 'soft'));
    const steps = make('ol');
    bank.steps.forEach((step) => steps.append(make('li', step)));
    if (bank.steps.length) box.append(steps);
    if (bank.url) box.append(link(say('open', { bank: bank.title }), bank.url, 'button'));

    if (bank.registers && !ready(bank)) {
      const label = make('label', say('email'));
      const mail = make('input');
      mail.type = 'email';
      mail.id = 'register';
      label.htmlFor = mail.id;
      const row = make('div', '', 'buttons');
      const register = () => done('/register', { email: mail.value }, say('registered', { bank: bank.title }));
      row.append(button(say('register'), register, 'main'));
      box.append(label, mail, make('p', say('email_note', { bank: bank.title }), 'soft'), row);
    }

    const inputs = bank.fields.map((field) => {
      const label = make('label', field.title + (field.needed ? '' : ' (' + say('optional') + ')'));
      const input = make('input');
      input.type = field.type === 'key' ? 'password' : field.type;
      input.autocomplete = 'off';
      input.spellcheck = false;
      input.id = field.name;
      if (field.there) input.placeholder = say('there');
      label.htmlFor = input.id;
      box.append(label, input);
      return input;
    });
    const save = () => done('/save', { values: Object.fromEntries(inputs.map((input) => [input.id, input.value])) });
    inputs.forEach((input) => { input.onkeydown = (event) => { if (event.key === 'Enter') save(); }; });

    const row = make('div', '', 'buttons');
    if (inputs.length === 1 && bank.fields[0].type === 'key' && navigator.clipboard?.readText) {
      row.append(button(say('paste'), async () => {
        try {
          inputs[0].value = (await navigator.clipboard.readText()).trim();
        } catch {
          inputs[0].focus();
          return tell(say('no_clipboard'), 'bad');
        }
        return save();
      }, 'main'));
    }
    row.append(button(say('save'), save));
    if (asks(bank) && bank.state === 'undecided') {
      row.append(button(say('later'), () => { later.add(bank.key); open = null; draw(); }));
      row.append(button(say('ignore'), () => done('/ignore', { ignore: true })));
    } else if (open) {
      row.append(button(say('close'), () => { open = null; draw(); }));
    }
    box.append(row, status);
    if (bank.terms) box.append(link(say('terms'), bank.terms, 'soft'));
    return box;
  };

  const line = (bank) => {
    const row = make('div', '', 'row');
    const text = make('div');
    const check = checks[bank.key];
    const kinds = { works: 'soft good', refused: 'soft bad' };
    text.append(make('strong', bank.title), make('div', say(check ? 'check_' + check : 'state_' + bank.state), kinds[check] || 'soft'));
    row.append(text);
    if (bank.state === 'ignored') {
      row.append(button(say('unignore'), async () => { await send('/ignore', bank, { ignore: false }); draw(); }));
    }
    if (bank.fields.length) {
      row.append(button(say(ready(bank) ? 'replace' : 'give'), () => {
        open = bank.key;
        draw();
        at('now').scrollIntoView();
      }));
    }
    if (bank.state === 'ready' || bank.state === 'keyless') {
      const again = button(say('check'), async () => { again.disabled = true; await send('/check', bank); draw(); });
      row.append(again);
    }
    return row;
  };

  function draw(note) {
    const left = banks.filter((bank) => bank.state === 'undecided' && !later.has(bank.key));
    const now = banks.find((bank) => bank.key === open) || left[0];
    at('title').textContent = words.title;
    at('lead').textContent = left.length ? say('left', { count: left.length }) : say('all_done');
    const parts = [];
    if (note) parts.push(make('p', note, 'good'));
    if (now) parts.push(card(now));
    at('now').replaceChildren(...parts);
    const have = banks.filter((bank) => bank.state === 'ready');
    at('have').replaceChildren(...(have.length ? [make('h2', words.have)] : []), ...have.map(line));
    const others = banks.filter((bank) => bank !== now && bank.state !== 'ready');
    at('rest').hidden = !others.length;
    at('rest-title').textContent = words.others;
    at('others').replaceChildren(...others.map(line));
  }
  draw();
})();

import { app } from './fixture.mjs';
export function nativeAdapter(sky) {
  let current;
  return {
    name: 'codex-native',
    async state() { current = await sky.get_app_state({ app, disableDiff: true }); return current.text; },
    index(id) {
      const line = current.text.split('\n').find(l => l.includes(`ID: ${id}`));
      if (!line) throw new Error(`Missing ${id}`);
      return Number(line.trim().match(/^\d+/)[0]);
    },
    set: (element_index, value) => sky.set_value({ app, element_index, value }),
    click: (x, y, right = false) => sky.click({ app, x, y, mouse_button: right ? 'right' : 'left' }),
    drag: (from_x, from_y, to_x, to_y) => sky.drag({ app, from_x, from_y, to_x, to_y }),
    key: key => sky.press_key({ app, key }),
    focus: element_index => sky.click({ app, element_index }),
    type: text => sky.type_text({ app, text }),
    scroll: async () => {
      const line = current.text.split('\n').find(l => l.includes('scroll area'));
      const element_index = Number(line.trim().match(/^\d+/)[0]);
      return sky.scroll({ app, element_index, direction: 'down', pages: 1 });
    },
    paste: text => sky.paste({ app, text, format: 'text' })
  };
}

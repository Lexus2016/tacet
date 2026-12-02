import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { cleanupRules, upgradeCleanup } from './cleanup-prompt.mjs';

test('ships the same dictation editing rules on the gateway and in native clients', () => {
  const swift = readFileSync(new URL('../Sources/Tacet/Cleanup/CleanupPipeline.swift', import.meta.url), 'utf8');
  assert.ok(swift.includes(cleanupRules.split('\n').map(line => '        ' + line).join('\n')));
});

test('preserves translation, selection editing and quoted system instructions', () => {
  for (const prompt of ['Translate the user’s text into Polish.', 'Edit the selected text.', cleanupRules]) {
    const messages = [{ role: 'system', content: prompt }, { role: 'user', content: cleanupRules }];
    const before = structuredClone(messages);
    upgradeCleanup(messages);
    assert.deepEqual(messages, before);
  }
});

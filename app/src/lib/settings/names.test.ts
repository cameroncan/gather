// Run with: npm run test:unit
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { likelyDoubles, probablySame } from './names.ts';

test('names typed two ways are spotted', () => {
	assert.ok(probablySame('Ethan B.', 'Ethan B'));
	assert.ok(probablySame('ethan  b', 'Ethan B.'));
	assert.ok(probablySame('Ethan B', 'Ethan Bennett'));
	assert.ok(probablySame('Sister Lee', 'sister lee'));
	assert.ok(probablySame('Zoë M.', 'Zoe M'));
});

test('different people are left alone', () => {
	assert.ok(!probablySame('Ethan Brown', 'Ethan Bennett'));
	assert.ok(!probablySame('Ethan B', 'Ethan K'));
	assert.ok(!probablySame('Ethan', 'Ethan B'));
	assert.ok(!probablySame('Sam', 'Samuel'));
});

test('doubles are grouped, the most-used first', () => {
	const n = (id: string, name: string, uses: number) => ({ id, name, uses, last: null, groups: [] });
	const groups = likelyDoubles([n('1', 'Ethan B', 1), n('2', 'Liam K.', 3), n('3', 'Ethan B.', 4), n('4', 'Ethan Bennett', 2)]);
	assert.deepEqual(groups.map((g) => g.map((x) => x.name)), [['Ethan B.', 'Ethan Bennett', 'Ethan B']]);
});

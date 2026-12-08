import {test} from 'node:test';import assert from 'node:assert/strict';import {quote} from '../public/pricing.js';
const shop={shipping_fee:160,free_shipping_threshold:3000},products=[{id:'sausage',price:250},{id:'intestine',price:225}];
test('empty cart has no shipping fee',()=>assert.deepEqual(quote(shop,products,{}),{subtotal:0,shippingFee:0,total:0}));
test('one jin of each costs 635 including shipping',()=>assert.deepEqual(quote(shop,products,{sausage:1,intestine:1}),{subtotal:475,shippingFee:160,total:635}));
test('below threshold includes frozen shipping',()=>assert.equal(quote(shop,products,{sausage:11}).total,2910));
test('exactly 3000 qualifies for free shipping',()=>assert.deepEqual(quote(shop,products,{sausage:12}),{subtotal:3000,shippingFee:0,total:3000}));
test('above threshold qualifies for free shipping',()=>assert.equal(quote(shop,products,{sausage:13}).shippingFee,0));
test('other shops default to no shipping fee',()=>assert.equal(quote({},products,{sausage:1}).total,250));

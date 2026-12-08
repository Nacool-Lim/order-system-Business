export function quote(shop,products,cart){
 const subtotal=products.reduce((sum,p)=>sum+p.price*(cart[p.id]||0),0);
 const shippingFee=subtotal>0&&subtotal<shop.free_shipping_threshold?(shop.shipping_fee||0):0;
 return {subtotal,shippingFee,total:subtotal+shippingFee};
}

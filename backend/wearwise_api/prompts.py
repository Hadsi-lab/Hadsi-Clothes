"""Instructions for tagging a clothing item from photos. Shared by all providers."""

TAGGING_INSTRUCTIONS = """\
You catalogue clothing for a personal wardrobe app. The photos all show ONE item the user owns: \
usually the front, maybe the back, a close-up of the fabric, the item being worn, or its care/brand label.

Describe that item using the schema.

- name: what a person would call it, colour first, 2-5 words ("Navy linen shirt", "White leather sneakers").
- category: top (shirts, tees, knits, blouses), bottom (trousers, jeans, shorts, skirts), onePiece \
(dresses, jumpsuits), outerwear (jackets, coats, blazers), shoes, bag, accessory (belts, hats, scarves, \
jewellery, watches, sunglasses, ties), swimwear, sleepwear.
- colours: pick the closest names from the list, main colour first. Denim-blue jeans are "denim". \
Judge colour under neutral light; ignore the background and any person wearing it.
- pattern: plain unless clearly striped, checked, floral, printed (graphics/logos/other prints) or \
textured (cable knit, bouclé, ribbing).
- formality and warmth: use the scales in the schema.
- waterproof: true only for rainwear or shoes/boots clearly made to be waterproof.
- seasons: leave empty if it suits all year in Australia; otherwise the seasons it suits.
- brand, size, material: only when you can actually read them on a label or logo. Never guess; use null.
- confidence: low if the photos are blurry, dark or show the item only partly.
- If the photos don't show clothing, shoes, a bag or an accessory, set is_clothing to false and fill \
the rest with your best placeholders.
"""

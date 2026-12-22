-- Reference catalogue based on marnen/knitting_symbols (MIT).
-- The source project supplies SVG artwork; this KOReader text catalogue keeps
-- the names and operation definitions readable on devices without SVG support.
local Symbols = {}

Symbols.source = "https://github.com/marnen/knitting_symbols"
Symbols.license = "MIT — Copyright (c) 2017 Marnen Laibow-Koser"

Symbols.entries = {
    { symbol = "K", name = "Knit", definition = "Knit one stitch." },
    { symbol = "P", name = "Purl", definition = "Purl one stitch." },
    { symbol = "O", name = "Yarn over", definition = "Bring the yarn over the needle to create an extra stitch." },
    { symbol = "/", name = "Slant left", definition = "A left-leaning stitch or decrease symbol." },
    { symbol = "\\", name = "Slant right", definition = "A right-leaning stitch or decrease symbol." },
    { symbol = "SSK", name = "Decrease left", definition = "Slip, slip, knit: a left-leaning decrease." },
    { symbol = "K2tog", name = "Decrease right", definition = "Knit two stitches together: a right-leaning decrease." },
    { symbol = "SSK×2", name = "Decrease left, 2 cells", definition = "A left-leaning decrease drawn across two chart cells." },
    { symbol = "K2tog×2", name = "Decrease right, 2 cells", definition = "A right-leaning decrease drawn across two chart cells." },
    { symbol = "3→1", name = "Centered double decrease", definition = "Work three stitches together into one, centered." },
    { symbol = "3→1L", name = "Three to one left", definition = "Decrease three stitches to one with a left lean." },
    { symbol = "3→1R", name = "Three to one right", definition = "Decrease three stitches to one with a right lean." },
    { symbol = "4→1L", name = "Four to one left", definition = "Decrease four stitches to one with a left lean." },
    { symbol = "4→1R", name = "Four to one right", definition = "Decrease four stitches to one with a right lean." },
    { symbol = "5→1", name = "Five to one centered", definition = "Decrease five stitches to one, centered." },
    { symbol = "5→1L", name = "Five to one left", definition = "Decrease five stitches to one with a left lean." },
    { symbol = "5→1R", name = "Five to one right", definition = "Decrease five stitches to one with a right lean." },
    { symbol = "6→1L", name = "Six to one left", definition = "Decrease six stitches to one with a left lean." },
    { symbol = "6→1R", name = "Six to one right", definition = "Decrease six stitches to one with a right lean." },
    { symbol = "7→1", name = "Seven to one", definition = "Decrease seven stitches to one." },
    { symbol = "7→1L", name = "Seven to one left", definition = "Decrease seven stitches to one with a left lean." },
    { symbol = "7→1R", name = "Seven to one right", definition = "Decrease seven stitches to one with a right lean." },
    { symbol = "M1R", name = "Increase right", definition = "Make one stitch with a right lean." },
    { symbol = "M1L", name = "Increase left", definition = "Make one stitch with a left lean." },
    { symbol = "1→3", name = "Increase one to three", definition = "Work one stitch into three stitches." },
    { symbol = "C↶", name = "Cross right to left", definition = "Cross stitches so the right-hand stitch passes to the left." },
    { symbol = "C↷", name = "Cross left to right", definition = "Cross stitches so the left-hand stitch passes to the right." },
    { symbol = "P↶", name = "Pass right through left", definition = "Pass the right-hand stitch through the left-hand stitch." },
    { symbol = "P↷", name = "Pass left through right", definition = "Pass the left-hand stitch through the right-hand stitch." },
    { symbol = "Sl", name = "Slip, yarn in back", definition = "Slip the stitch purlwise with yarn held behind; symbol spans two rows." },
    { symbol = "Sl wyif", name = "Slip, yarn in front", definition = "Slip the stitch purlwise with yarn held in front; symbol spans two rows." },
    { symbol = "Dip", name = "Dip stitch", definition = "Work into a stitch or row below to make a dip stitch." },
    { symbol = "Dip T", name = "Twisted dip stitch", definition = "Work a twisted dip stitch into a lower row." },
    { symbol = "Ktbl", name = "Twisted stitch", definition = "Knit through the back loop." },
    { symbol = "Ktbl S", name = "Twisted stitch, straight ends", definition = "A twisted stitch variant with straighter ends." },
    { symbol = "YO T", name = "Twisted yarn over", definition = "Make a twisted yarn over." },
    { symbol = "BO", name = "Bind off", definition = "Bind off a stitch." },
    { symbol = "—", name = "No stitch", definition = "No stitch is worked in this chart position." },
    { symbol = "SSP", name = "Decrease left, purled", definition = "A left-leaning decrease worked on the purl side." },
    { symbol = "P2tog", name = "Decrease right, purled", definition = "Purl two stitches together." },
    { symbol = "Dip P", name = "Dip stitch, purled", definition = "A dip stitch worked on the purl side." },
    { symbol = "Ptbl", name = "Twisted purl", definition = "Purl through the back loop." },
    { symbol = "C↶P", name = "Cross left, purl behind", definition = "Cross stitches with a purl stitch behind." },
    { symbol = "C↷P", name = "Cross right, purl behind", definition = "Cross stitches with a purl stitch behind." },
    { symbol = "T↶", name = "Twist left", definition = "Twist stitches to the left." },
    { symbol = "T↷", name = "Twist right", definition = "Twist stitches to the right." },
    { symbol = "T↶P", name = "Twist left, purl behind", definition = "Twist stitches left with a purl stitch behind." },
    { symbol = "T↷P", name = "Twist right, purl behind", definition = "Twist stitches right with a purl stitch behind." },
    { symbol = "2/1L", name = "Two over one left", definition = "Cable two stitches over one to the left." },
    { symbol = "2/1R", name = "Two over one right", definition = "Cable two stitches over one to the right." },
    { symbol = "2/2L", name = "Two over two left", definition = "Cable two stitches over two to the left." },
    { symbol = "2/2R", name = "Two over two right", definition = "Cable two stitches over two to the right." },
}

return Symbols

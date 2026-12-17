-- Small draggable image overlay for the captured knitting chart key.
local InputContainer = require("ui/widget/container/inputcontainer")
local MovableContainer = require("ui/widget/container/movablecontainer")
local FrameContainer = require("ui/widget/container/framecontainer")
local VerticalGroup = require("ui/widget/verticalgroup")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local TextWidget = require("ui/widget/textwidget")
local Font = require("ui/font")
local Button = require("ui/widget/button")
local ImageWidget = require("ui/widget/imagewidget")
local Device = require("device")
local Screen = Device.screen
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local FloatingLegend = InputContainer:extend{
    file = nil,
    on_close = nil,
}

function FloatingLegend:init()
    local max_w = math.floor(Screen:getWidth() * 0.43)
    local max_h = math.floor(Screen:getHeight() * 0.42)
    local image = ImageWidget:new{
        file = self.file,
        width = max_w,
        height = max_h,
        scale_factor = 0,
        with_borders = false,
    }
    local close = Button:new{
        text = _("×"),
        callback = function()
            if self.on_close then self.on_close() end
            UIManager:close(self)
        end,
    }
    local header = HorizontalGroup:new{
        TextWidget:new{
            text = _("Legend · hold and drag"),
            face = Font:getFace("smallinfofont"),
        },
        close,
    }
    self.frame = FrameContainer:new{
        padding = Screen:scaleBySize(5),
        bordersize = Screen:scaleBySize(1),
        radius = Screen:scaleBySize(3),
        background = 0,
        VerticalGroup:new{
            header,
            image,
        },
    }
    self.movable = MovableContainer:new{
        self.frame,
        alpha = 0.94,
        anchor = function()
            return { x = Screen:scaleBySize(8), y = Screen:scaleBySize(8), w = 0, h = 0 }
        end,
    }
    self[1] = self.movable
    self.ges_events = self.movable.ges_events
    self.dimen = self.movable:getSize()
    self.movable.dimen = self.dimen
end

function FloatingLegend:paintTo(bb, x, y)
    self.movable:paintTo(bb, x, y)
    self.dimen = self.movable.dimen
end

function FloatingLegend:onMovableSwipe(...)
    return self.movable:onMovableSwipe(...)
end
function FloatingLegend:onMovableTouch(...)
    return self.movable:onMovableTouch(...)
end
function FloatingLegend:onMovableHold(...)
    return self.movable:onMovableHold(...)
end
function FloatingLegend:onMovableHoldPan(...)
    return self.movable:onMovableHoldPan(...)
end
function FloatingLegend:onMovableHoldRelease(...)
    return self.movable:onMovableHoldRelease(...)
end
function FloatingLegend:onMovablePan(...)
    return self.movable:onMovablePan(...)
end
function FloatingLegend:onMovablePanRelease(...)
    return self.movable:onMovablePanRelease(...)
end

return FloatingLegend

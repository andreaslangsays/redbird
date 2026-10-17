import XCTest
import AppKit
import SwiftUI
@testable import Redbird

@MainActor final class ImmediateStepButtonTests: XCTestCase {
    func testHostedDisabledStepPropagatesEnabledState() throws {
        var calls=0
        let host=NSHostingView(rootView:StepKeyButton(label:"1",action:{ calls+=1 }).disabled(true))
        host.frame=NSRect(x:0,y:0,width:80,height:60)
        host.layoutSubtreeIfNeeded()
        func find(_ view:NSView)->NativePressView? {
            if let press=view as? NativePressView { return press }
            for child in view.subviews { if let press=find(child) { return press } }
            return nil
        }
        let press=try XCTUnwrap(find(host))
        XCTAssertFalse(press.inputEnabled)
        let down=try XCTUnwrap(NSEvent.mouseEvent(with:.leftMouseDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,eventNumber:1,clickCount:1,pressure:1))
        press.mouseDown(with:down)
        XCTAssertEqual(calls,0)
    }
    func testDisabledNativeButtonDoesNotTriggerOrShowPressedFeedback() throws {
        let view=NativePressView(frame:NSRect(x:0,y:0,width:40,height:30))
        view.inputEnabled=false
        var calls=0,pressed=false
        view.action={calls+=1};view.onPressedChanged={pressed=$0}
        let down=try XCTUnwrap(NSEvent.mouseEvent(with:.leftMouseDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,eventNumber:1,clickCount:1,pressure:1))
        view.mouseDown(with:down)
        XCTAssertEqual(calls,0);XCTAssertFalse(pressed)
    }
    func testStepActionHappensOnMouseDownExactlyOnce() throws {
        let view=NativePressView(frame:NSRect(x:0,y:0,width:40,height:30))
        var calls=0, pressed=false
        view.action={ calls+=1 };view.onPressedChanged={ pressed=$0 }
        let down=try XCTUnwrap(NSEvent.mouseEvent(with:.leftMouseDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,eventNumber:1,clickCount:1,pressure:1))
        let up=try XCTUnwrap(NSEvent.mouseEvent(with:.leftMouseUp,location:.zero,modifierFlags:[],timestamp:0.5,windowNumber:0,context:nil,eventNumber:2,clickCount:1,pressure:0))
        view.mouseDown(with:down)
        XCTAssertEqual(calls,1);XCTAssertTrue(pressed)
        view.mouseUp(with:up)
        XCTAssertEqual(calls,1);XCTAssertFalse(pressed)
    }
}

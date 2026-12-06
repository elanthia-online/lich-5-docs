# frozen_string_literal: true

# Namespace for the Lich 5 scripting engine and its subsystems.
module Lich
  # Namespace for WebUI protocol and contract definitions.
  module WebUI
    # Namespace for WebUI contract specifications defining message shapes and event schemas.
    module Contract
      # Hash of named facilities exposed by the WebUI contract.
      #
      # Each facility defines a shape (the data structure), a scope (how the facility is
      # shared across components), and optional metadata. Facilities include:
      # - accelerators: array of key-target-event bindings with shared scope
      # - geometry: viewer-scoped window position and dimensions
      # - notify: transient notifications with text and severity level
      # - focus: viewer-scoped component ID with focus state
      # - focus_revision: viewer-scoped revision counter for focus changes
      # - announce: viewer-scoped announcements with text and politeness level
      # - presentation: viewer-scoped presentation configuration
      #
      # @return [Hash] frozen hash mapping facility names (Symbol) to their contract definitions (Hash)
      FACILITIES = {
        accelerators: {
          shape: array(record(
                         keys: property(SHORT, required: true), target: property(CID, required: true),
                         event: property(IDENT, required: true)
                       ), max: BOUNDS[:collection]), scope: :shared,
        },
        geometry: {
          shape: record(
            width: property(GEOMETRY), height: property(GEOMETRY),
            x: property(GEOMETRY), y: property(GEOMETRY)
          ), scope: :viewer,
        },
        notify: {
          shape: record(
            text: property(BODY, required: true), level: property(enum(:info, :warn, :error), required: true)
          ), scope: :transient,
        },
        focus: { shape: CID, scope: :viewer },
        focus_revision: { shape: integer(min: 1, max: 2_147_483_647), scope: :viewer },
        announce: {
          shape: record(
            text: property(BODY, required: true),
            politeness: property(enum(:polite, :assertive), required: true)
          ), scope: :viewer,
        },
        presentation: {
          shape: PRESENTATION, scope: :viewer,
        },
      }.freeze

      # Schema for pointer input events (mouse clicks and movement).
      #
      # Defines the shape of pointer events including position (x, y), button identification
      # (1-3), timestamp, keyboard state mask (0-13), and optional click count for detecting
      # double-clicks. Marked as a lifecycle event.
      #
      # @return [Object] frozen event schema with lifecycle: true
      POINTER_EVENT = event(record(
                              x: property(GEOMETRY, required: true), y: property(GEOMETRY, required: true),
                              button: property(integer(min: 1, max: 3), required: true),
                              time: property(integer(min: 0), required: true),
                              state: property(integer(min: 0, max: 13), required: true),
                              click_count: property(integer(min: 1, max: 2))
                            ), lifecycle: true).freeze

      # Hash of event schemas for page lifecycle and user input events.
      #
      # Maps event names to their schemas:
      # - pointer_press: mouse button events with geometry and state
      # - key_press: keyboard key-down events with keyval and state
      # - key_release: keyboard key-up events with keyval and state
      # - window_state: window minimize/restore notifications
      # - configure: measured host geometry, monitor configuration, and screen layout
      # - close: window close events with reason (user/owner/timeout), marks terminal event
      # - attach: lifecycle event fired when page attaches
      # - detach: lifecycle event fired when page detaches
      #
      # @return [Hash] frozen hash mapping event names (Symbol) to their event schemas
      PAGE_LIFECYCLE_EVENTS = {
        pointer_press: POINTER_EVENT,
        key_press: event(record(keyval: property(integer(min: 0, max: 0x10ffff), required: true),
                                state: property(integer(min: 0, max: 13), required: true)), ordered: true),
        key_release: event(record(keyval: property(integer(min: 0, max: 0x10ffff), required: true),
                                  state: property(integer(min: 0, max: 13), required: true)), ordered: true),
        window_state: event(record(minimized: property(BOOL, required: true)), lifecycle: true),
        # Measured host geometry is notification data, not a form submission.
        configure: event(record(
                           width: property(integer(min: 0, max: 65_536), required: true),
                           height: property(integer(min: 0, max: 65_536), required: true),
                           position: property(array(integer(min: -65_536, max: 65_536), min: 2, max: 2), required: true),
                           monitors: property(record(
                                                source: property(enum(:native, :browser, :unavailable), required: true),
                                                screens: property(array(record(
                                                                          x: property(GEOMETRY, required: true), y: property(GEOMETRY, required: true),
                                                                          width: property(integer(min: 1, max: 65_536), required: true),
                                                                          height: property(integer(min: 1, max: 65_536), required: true),
                                                                          primary: property(BOOL, required: true), active: property(BOOL, required: true)
                                                                        ), max: 32), required: true)
                                              ))
                         )),
        close: event(record(reason: property(enum(:user, :owner, :timeout), required: true)), terminal: true, lifecycle: true),
        attach: event(nil, lifecycle: true),
        detach: event(nil, lifecycle: true),
      }.freeze
    end
  end
end

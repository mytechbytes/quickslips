defmodule QuickSlipsWeb.ContactLiveTest do
  # The contact address is a setting of the whole application, so these tests run one at a time.
  use QuickSlipsWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import QuickSlips.SiteHelpers

  # The page where a visitor writes to the owner. The form is the Pratham Desk web component, which talks to
  # Pratham Desk from the browser, so what is tested here is what the page hands to it.

  setup do
    put_contact_email("owner@example.org")
    :ok
  end

  describe "the page" do
    test "is there for everybody, with an empty component for Pratham Desk to draw", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/contact")

      assert has_element?(view, "h1#contact-title")
      assert has_element?(view, "#contact-lead")

      assert has_element?(
               view,
               ~s(#contact-form[phx-update=ignore] pratham-form[type=contact_us][confirm])
             )

      refute has_element?(view, "pratham-form input")
    end

    test "offers the owner's address for those who prefer e-mail", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/contact")

      assert has_element?(
               view,
               ~s(#contact-email-fallback a[href="mailto:owner@example.org"]),
               "owner@example.org"
             )
    end

    test "has no form when there is no address to tell: it says so", %{conn: conn} do
      put_contact_email(nil)
      {:ok, view, _html} = live(conn, ~p"/contact")

      assert has_element?(view, "#contact-unavailable")
      refute has_element?(view, "pratham-form")
    end
  end
end
